local P = require("esim_autoswitch.xe300_recovery")
local F = require("xe300_fixtures")
local f = require("engine_fixtures")
local both = {{1200,"roamless"},{1890,"eiot"}}
local once = {{1200,"roamless"}}

local function unchanged(t, change)
  local events = F.run("eiot", 3600, change)
  t.eq(events, {})
end

return {
  ["native retries then validate at five minutes without proposing a repair"] = function(t)
    local _,early,actions=F.run("eiot",270)
    t.eq(early.reason,"native_retries")
    t.eq(actions,{})
    local _,s,repairs=F.run("eiot",300)
    t.eq(s.validated,300)
    t.eq(s.reason,"outage_validated")
    t.eq(repairs,{})
    t.eq(s.revision,0)
  end,
  ["each repair stays on the original profile and occurs only once per day-long incident"] = function(t)
    for _,start in ipairs({"eiot","roamless"}) do
      local events,s,repairs=F.run(start,86400)
      t.eq(repairs,{{600,"reconnect",start},{900,"modem_restart",start}})
      t.eq(s.revision,#events+2)
      t.eq(s.attempts,#events)
      t.eq(events[1][1],1200)
    end
  end,
  ["data at every threshold cancels escalation before that proposal"] = function(t)
    for _,at in ipairs({300,600,630,840,900,930,1200}) do
      local events,_,repairs=F.run("eiot",3600,function(o,n) o.tcp2=n>=at end)
      t.eq(events,{})
      t.eq(#repairs,at<=600 and 0 or at<=900 and 1 or 2)
    end
  end,
  ["unverified capabilities, card backup or stale readings block local actions"] = function(t)
    for _,bad in ipairs({
      function(o) o.capabilities=nil end, function(o) o.capabilities.reconnect=false end,
      function(o) o.backup_disabled=nil end, function(o) o.backup_disabled=false end,
      function(o) o.card_mono=0 end, function(o) o.card=nil end,
      function(o) o.apn_matches=false end, function(o) o.journal_ready=false end,
    }) do
      for _,at in ipairs({570,600}) do
        local events,s,repairs=F.run("eiot",2400,function(o,n) if n==at then bad(o) end end)
        t.eq(events,{})
        t.eq(repairs,{})
        t.eq(s.phase,"hold")
      end
    end
    local events,s,repairs=F.run("eiot",2400,function(o) o.capabilities.modem_restart=nil end)
    t.eq(s.reason,"unverified_repair")
    t.eq(#repairs,1)
    t.eq(events,{})
  end,
  ["lost or unrelated repair acknowledgment locks the incident"] = function(t)
    for _,at in ipairs({630,930}) do
      for _,k in ipairs({"kind","sent","incident","source","all"}) do
        local events,s,repairs=F.run("eiot",2400,function(o,n)
          if n==at then
            if k=="all" then o.completed=nil else o.completed[k]=nil end
          end
        end)
        t.eq(s.reason,"repair_uncertain")
        t.eq(events,{})
        t.eq(#repairs,at==630 and 1 or 2)
      end
    end
  end,
  ["a break in evidence cannot replenish the repair budget"] = function(t)
    local events,_,repairs=F.run("eiot",3600,function(o,n) if n==720 then o.reg=nil end end)
    t.eq(repairs,{{600,"reconnect","eiot"},{1650,"modem_restart","eiot"}})
    t.eq(events,{{1950,"roamless"},{2640,"eiot"}})
  end,
  ["a depleted source skips repairs and an unfunded default blocks switching"] = function(t)
    for _,start in ipairs({"eiot","roamless"}) do
      local events,_,repairs=F.run(start,2400,function(o) o.plans[start].credit_verified=false end)
      t.eq(repairs,{})
      t.eq(events,start=="eiot" and {} or {{1200,"eiot"}})
    end
  end,
  ["external Roamless reactivation restores data with unchanged configured APN"] = function(t)
    local events,s,repairs=F.run("eiot",3600,function(o,n)
      o.configured_apn="roamless"
      o.apn_matches=nil
      if n>=240 then
        o.card=F.sample(n,"roamless").card
        o.tcp1=true
      end
    end)
    t.eq(events,{})
    t.eq(repairs,{})
    t.eq(s.check,{profile="roamless",registration="roaming",apn="unknown",data="up"})
    t.eq(s.phase,"hold")
  end,
  ["profile-specific APN evidence never substitutes for data"] = function(t)
    for _,mode in ipairs({"mismatch","stale","other","matched"}) do
      local events,s=F.run("eiot",2400,function(o,n)
        if n>=1230 then
          if mode=="mismatch" then o.apn_matches=false end
          if mode=="stale" then o.apn_mono=1200 end
          if mode=="other" then o.apn_role="eiot" end
          o.traffic=n>=1350
        end
      end)
      t.eq(events,once)
      t.eq(s.check.profile,"roamless")
      t.eq(s.check.data,"up")
      t.eq(s.check.apn,(mode=="matched" or mode=="mismatch") and mode or "unknown")
    end
  end,
  ["data during selection allows confirmation but forbids further proposals"] = function(t)
    for _,at in ipairs({1230,1920}) do
      local events,s=F.run("eiot",3600,function(o,n) o.tcp1=n==at end)
      t.eq(events,at==1230 and once or both)
      t.eq(s.source,at==1230 and "roamless" or "eiot")
      t.eq(s.review_required,true)
      t.eq(s.phase,"hold")
    end
  end,
  ["both profiles fail, confirmed EIOT stays selected until manual review"] = function(t)
    for _,start in ipairs({"eiot","roamless"}) do
      local _,s=F.run(start,86400)
      t.eq(P.DEFAULT_PROFILE,"eiot")
      t.eq(s.source,"eiot")
      t.eq(s.confirmed_default,"eiot")
      t.eq(s.pending,nil)
      t.eq(s.review_required,true)
      local o=F.sample(86430,"eiot")
      o.traffic=true
      local after,event=P.step(s,o)
      t.eq(after,s)
      t.eq(event,nil)
      t.eq(P.restart(after).confirmed_default,nil)
    end
  end,
  ["card already reverted to EIOT, no duplicate profile request"] = function(t)
    local events,s=F.run("eiot",3600,function(o,n)
      if n>=1890 then o.card=F.sample(n,"eiot").card end
    end)
    t.eq(events,once)
    t.eq(s.attempts,1)
    t.eq(s.confirmed_default,"eiot")
    t.eq(s.review_required,true)
    t.eq(s.phase,"hold")
  end,
  ["one external EIOT reading or stale evidence never proves return"] = function(t)
    for _,mode in ipairs({"stale","gap","reverted","missing"}) do
      local events,s=F.run("eiot",3600,function(o,n)
        if n==1860 then o.card=F.sample(n,"eiot").card end
        if n==1890 then
          if mode=="gap" then o.mono=n+60 end
          if mode=="missing" then o.card=nil end
          if mode=="stale" then o.card=F.sample(n,"eiot").card o.card_mono=1860 end
        end
      end)
      t.eq(events,once)
      t.eq(s.confirmed_default,nil)
      t.eq(s.review_required,true)
      t.eq(s.phase,"hold")
    end
  end,
  ["failed EIOT return stays unconfirmed and locked without a third attempt"] = function(t)
    local events,s=F.run("eiot",86400,function(o,n)
      if n>1890 then o.card=F.sample(n,"roamless").card end
    end)
    t.eq(events,both)
    t.eq(s.confirmed_default,nil)
    t.eq(s.reason,"unconfirmed")
    t.eq(s.review_required,true)
  end,
  ["24h down from EIOT allows one trial and one confirmed return only"] = function(t)
    local events,s = F.run("eiot",86400)
    t.eq(events,both)
    t.eq(s.phase,"hold")
    t.eq(s.reason,"eiot_confirmed")
    t.eq(s.attempts,2)
  end,
  ["24h down from Roamless permits EIOT once"] = function(t)
    local events,s = F.run("roamless",86400)
    t.eq(events,{{1200,"eiot"}})
    t.eq(s.reason,"eiot_confirmed")
  end,
  ["14-minute interruption recovers without switching"] = function(t)
    unchanged(t,function(o,n) o.traffic=n>=840 end)
  end,
  ["working data always wins including contradictory registration"] = function(t)
    for _,k in ipairs({"tcp1","tcp2","traffic","icmp"}) do
      unchanged(t,function(o) o[k],o.ip,o.reg=true,false,"none" end)
    end
  end,
  ["ICMP blocking with usable TCP and intermittent successful traffic"] = function(t)
    unchanged(t,function(o) o.tcp2=true end)
    unchanged(t,function(o,n) o.traffic=n%1200==0 end)
  end,
  ["working Roamless never triggers a timed return"] = function(t)
    local events,s=F.run("eiot",7200,function(o,n) o.tcp1=n==1500 end)
    t.eq(events,once)
    t.eq(s.reason,"data_seen_review")
  end,
  ["LTE detached with fresh counters can qualify without IP"] = function(t)
    t.eq(F.run("eiot",3000,function(o) o.reg,o.ip="none",false end),both)
  end,
  ["lost counters, unbound probes or partial failures do not count"] = function(t)
    for _,k in ipairs({"bound","ip","reg","counters_valid","tcp1","tcp2","traffic","icmp"}) do
      unchanged(t,function(o) o[k]=nil end)
    end
    unchanged(t,function(o) o.reg,o.ip,o.counters_valid="none",false,false end)
  end,
  ["unknown sample resets the full outage timer"] = function(t)
    local events=F.run("eiot",2400,function(o,n) if n==1140 then o.tcp1=nil end end)
    t.eq(events,{{2370,"roamless"}})
  end,
  ["gaps over 45s, repeated or backwards time cannot trigger"] = function(t)
    for _,stride in ipairs({0,46,60}) do
      unchanged(t,function(o,n) o.mono=n*stride/30 o.card_mono=o.mono end)
    end
    unchanged(t,function(o,n) if n==1170 then o.mono=10 end end)
  end,
  ["45s samples still require the minimum count in addition to elapsed time"] = function(t)
    local events=F.run("eiot",1200,function(o,n) o.mono=n*1.5 o.card_mono=o.mono end)
    t.eq(events,once) -- 41st sample, 1800 seconds on the device clock
  end,
  ["wall clock corrections cannot advance elapsed timers"] = function(t)
    t.eq(F.run("eiot",3000,function(o,n) o.wall=f.T0+(n%60)*100 end),both)
  end,
  ["missing prerequisites, including stock cap, block proposals"] = function(t)
    for _,k in ipairs({"operator_idle","command_uncertain","exclusive","cap_clear","clock_ok",
      "return_verified","journal_ready","wall","device","plans","card_verified"}) do
      unchanged(t,function(o,n) if n==1200 then o[k]=nil end end)
    end
    unchanged(t,function(o) o.device.ifname="rmnet_mhi0" end)
  end,
  ["credit and expiry checked for both trial and fallback"] = function(t)
    for _,role in ipairs({"eiot","roamless"}) do
      for _,k in ipairs({"apn_verified","credit_verified","usable_until"}) do
        unchanged(t,function(o) o.plans[role][k]=nil end)
      end
      unchanged(t,function(o) o.plans[role].usable_until=o.wall+3600 end)
    end
    local events,s=F.run("eiot",3000,function(o,n)
      if n>=1890 then o.plans.eiot.credit_verified=false end
    end)
    t.eq(events,once)
    t.eq(s.reason,"preflight_failed")
  end,
  ["empty Roamless balance can still allow a funded EIOT escape"] = function(t)
    t.eq(F.run("roamless",3000,function(o) o.plans.roamless.credit_verified=false end),{{1200,"eiot"}})
  end,
  ["two reads per repair, selection and confirmation"] = function(t)
    local reads=0
    local events,s=F.run("eiot",3000,function(o,n)
      if n==570 or n==600 or n==870 or n==900 or n>=1170 and n<=1260 or n>=1860 and n<=1950 then
        reads=reads+1
      else o.card=nil end
    end)
    t.eq(events,both)
    t.eq(reads,12)
    t.eq(s.reason,"eiot_confirmed")
  end,
  ["stale, conflicting, sparse or malformed card replies fail closed"] = function(t)
    for _,bad in ipairs({
      function(o) o.card=nil end, function(o) o.card_mono=0 end,
      function(o) o.card.code=500 end, function(o) o.card.data.env={iccid=f.B} end,
      function(_,p) p[1].iccid=123 end, function(_,p) p[2].iccid=f.C end,
      function(_,p) p[2].iccid=f.A end, function(_,p) p[2].class=1 end,
      function(_,p) p[1].class=nil end, function(_,p) p[2].state=1 end,
      function(_,p) p[1].state=0 end, function(_,p) p[1].state="1" end,
      function(_,p) p[2]=nil end, function(_,p) p[4]=p[2] end,
      function(_,p) p[1],p[2]=p[2],p[1] p[1].state,p[2].state=1,0 end,
    }) do
      unchanged(t,function(o,n) if n==1200 then bad(o,o.card.data.profile_list) end end)
    end
  end,
  ["role mapping cannot be inferred from row order or short labels"] = function(t)
    t.raises(function() P.begin("test","eiot",{eiot="1234",roamless=f.A}) end)
    t.raises(function() P.begin("test","eiot",{eiot=f.B,roamless=f.B}) end)
    t.eq(F.run("eiot",3000,function(o,n)
      local p=o.card.data.profile_list
      if n%60==0 then p[1],p[2]=p[2],p[1] end
    end),both)
  end,
  ["no blind retry on lost activation response, card error or late confirmation"] = function(t)
    for _,mode in ipairs({"late","missing","uncertain","reverted","gap"}) do
      local events,s=F.run("eiot",7200,function(o,n)
        if mode=="late" and n>1200 and n<=1380 then o.card=F.sample(n,"eiot").card end
        if n==1260 then
          if mode=="missing" then o.card=nil end
          if mode=="uncertain" then o.command_uncertain=true end
          if mode=="reverted" then o.card=F.sample(n,"eiot").card end
          if mode=="gap" then o.mono=n+60 end
        end
      end)
      t.eq(events,once)
      t.eq(s.phase,"hold")
    end
  end,
  ["automatic card fallback or simultaneous controller ends trial"] = function(t)
    for _,mode in ipairs({"fallback","owner"}) do
      local events,s=F.run("eiot",3000,function(o,n)
        if n==1800 then
          if mode=="owner" then o.exclusive=false else o.card=F.sample(n,"eiot").card end
        end
      end)
      t.eq(events,once)
      t.eq(s.phase,"hold")
    end
  end,
  ["restart at every phase preserves or locks the attempt budget"] = function(t)
    for _,at in ipairs({0,300,570,600,630,870,900,930,1170,1200,1230,1260,1860,1890,1920,1950}) do
      local _,s=F.run("eiot",at)
      local restored=P.restart(s)
      for n=0,2400,30 do
        local event
        restored,event=P.step(restored,F.sample(n))
        t.eq(event,nil)
      end
      t.eq(restored.attempts,s.attempts)
      t.eq(restored.incident,s.incident)
      t.eq(restored.reason,"restart_review")
    end
    t.eq(P.restart(nil).phase,"hold")
    t.eq(P.restart("corrupt").phase,"hold")
  end,
  ["original state is reusable and a proposal has no executable fields"] = function(t)
    local _,s=F.run("eiot",1170)
    local next_state,event=P.step(s,F.sample(1200))
    t.eq(event,{incident="lab1",attempt=1,would_try="roamless"})
    t.eq(s.attempts,0)
    t.eq(next_state.attempts,1)
  end,
}
