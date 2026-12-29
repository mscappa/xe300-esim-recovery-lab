-- Synthetic class-2 pair. No operating system, card or modem access.
local F=require("xe300_fixtures")
local P=require("esim_autoswitch.xe300_recovery")
local S=require("esim_autoswitch.xe300_session")
local function other(role) return role=="eiot" and "roamless" or "eiot" end
local function replay(start,change,limit)
  local s=F.start(start)
  local current,attempts=start,{}
  for n=0,limit or 3600,30 do
    if n==300 then current=other(start) end
    local o=F.sample(n,current,s)
    if change then change(o,n,s) end
    local event
    s,event=P.step(s,o)
    if event then
      assert(event.would_try and not event.would_repair)
      current=event.would_try
      attempts[#attempts+1]={n,current}
    end
  end
  return attempts,s
end

local attempt={{930,"roamless"}}
local fallback={{930,"roamless"},{1620,"eiot"}}
return {
  ["no baseline or guessed seed from initial role"] = function(t)
    local s=P.step(F.start("roamless"),F.sample(0,"eiot"))
    t.eq(s.reason,"no_recent_baseline")
    t.eq(s.adopted,nil)
    local _,initial=replay("roamless",nil,270)
    t.eq(initial.adopted,nil)
    t.eq(initial.phase,"watch")
  end,
  ["adopts only after two fresh reads with unchanged full pair in either order"] = function(t)
    for _,role in ipairs({"eiot","roamless"}) do
      local _,pending=replay(role,nil,300)
      t.eq(pending.adopted,nil)
      t.eq(pending.since,nil)
      t.eq(pending.phase,"verify_change")
      local _,s=replay(role,function(o,n)
        if n==330 then
          local p=o.card.data.profile_list
          p[1],p[2]=p[2],p[1]
        end
      end,330)
      t.eq(s.adopted,{kind="adopted",from=role,to=other(role),at=330})
      t.eq(s.source,other(role))
      t.eq(s.since,330)
      t.eq(s.attempts,0)
    end
  end,
  ["one bad read never becomes a recovery trigger"] = function(t)
    for _,bad in ipairs({
      function(o) o.card=nil end,
      function(o) o.card_mono=300 end,
      function(o) o.card_verified=false end,
      function(o) o.card.data.profile_list[1].class=1 end,
      function(o) o.card.data.profile_list[2].state=1 end,
      function(o) o.card=F.sample(330,"roamless").card end,
      function(o) o.mono=360 o.card_mono=360 end,
    }) do
      local events,s=replay("roamless",function(o,n) if n==330 then bad(o) end end)
      t.eq(events,{})
      t.eq(s.adopted,nil)
      t.eq(s.phase,"hold")
    end
  end,
  ["working replacement vetoes every recovery through the last sample"] = function(t)
    for _,start in ipairs({"roamless","eiot"}) do
      for n=330,930,30 do
        local events,s=replay(start,function(o,at) o.traffic=at==n end,1200)
        t.eq(events,{})
        t.eq(s.source,other(start))
        t.eq(s.reason,"external_data_seen")
        t.eq(s.recovery_used,nil)
      end
    end
  end,
  ["ten fresh failed minutes on a normal profile cover both outage types"] = function(t)
    for _,mode in ipairs({"detached","no_data"}) do
      local events,s=replay("roamless",function(o)
        if mode=="detached" then o.ip,o.reg=false,"none" end
      end,86400)
      t.eq(events,fallback)
      t.eq(s.confirmed_default,"eiot")
      t.eq(s.review_required,true)
      t.eq(s.recovery_used,true)
    end
    local events,s=replay("eiot",nil,86400)
    t.eq(events,{{930,"eiot"}})
    t.eq(s.confirmed_default,"eiot")
  end,
  ["unknown data resets the clock and no stale card can initiate recovery"] = function(t)
    local events=replay("roamless",function(o,n) if n==900 then o.tcp2=nil end end)
    t.eq(events,{{1530,"roamless"},{2220,"eiot"}})
    for _,at in ipairs({360,900,930}) do
      local a,s=replay("roamless",function(o,n) if n==at then o.card=nil end end)
      t.eq(a,{})
      t.eq(s.phase,"hold")
    end
  end,
  ["controller and eligibility gates remain mandatory on external changes"] = function(t)
    for _,bad in ipairs({
      function(o) o.backup_disabled=false end, function(o) o.backup_disabled=nil end,
      function(o) o.operator_idle=false end, function(o) o.exclusive=false end,
      function(o) o.command_uncertain=true end, function(o) o.cap_clear=false end,
      function(o) o.return_verified=nil end, function(o) o.plans.eiot.credit_verified=false end,
      function(o) o.plans.roamless.apn_verified=false end, function(o) o.journal_ready=nil end,
    }) do
      local a,s=replay("roamless",function(o,n) if n==930 then bad(o) end end)
      t.eq(a,{})
      t.eq(s.phase,"hold")
    end
  end,
  ["another outside change blocks a second cycle before or after selection"] = function(t)
    local a,s=replay("roamless",function(o,n)
      if n==600 then o.card=F.sample(n,"roamless").card end
    end)
    t.eq(a,{})
    t.eq(s.reason,"competing_change")
    local b,r=replay("roamless",function(o,n)
      if n>=1020 then o.card=F.sample(n,"eiot").card end
    end,86400)
    t.eq(b,attempt)
    t.eq(r.confirmed_default,"eiot")
    t.eq(r.recovery_used,true)
  end,
  ["successful recovery, no reply and uncertain reply never produce another attempt"] = function(t)
    for _,mode in ipairs({"data","lost","uncertain"}) do
      local events,s=replay("roamless",function(o,n)
        if mode=="data" and n>=1020 then o.tcp1=true end
        if mode=="lost" and n>930 then o.card=F.sample(n,"eiot").card end
        if mode=="uncertain" and n==960 then o.command_uncertain=true end
      end)
      t.eq(events,attempt)
      t.eq(s.recovery_used,true)
      t.eq(s.phase,"hold")
      t.eq(s.confirmed_default,nil)
    end
  end,
  ["outside change after a local proposal cannot replenish recovery budgets"] = function(t)
    for _,at in ipairs({630,720,930}) do
      local a,s,repairs=F.run("roamless",3600,function(o,n)
        if n>=at then o.card=F.sample(n,"eiot").card end
      end)
      t.eq(a,{})
      t.eq(s.reason,"competing_change")
      t.ok(#repairs>0)
    end
  end,
  ["adoption and one-shot latch saved before proposal without identifiers"] = function(t)
    local j={}
    function j.compare_store(old,row)
      if (j.row and j.row.revision)~=old then return false end
      j.row=row
      return true
    end
    local s=S.start("safe","roamless",F.start().profiles,j)
    for n=0,630,30 do s=S.advance(j,s,F.sample(n,n==0 and "roamless" or "eiot")) end
    t.eq(j.row,{incident="safe",attempts=0,revision=1,
      adopted={from="roamless",to="eiot",at=60}})
    local next_state,proposal=S.advance(j,s,F.sample(660,"eiot"))
    t.eq(proposal.would_try,"roamless")
    t.eq(j.row.recovery_used,true)
    t.eq(j.row.pending,"roamless")
    t.eq(next_state.recovery_used,true)
    local blocked,dup=S.advance(j,s,F.sample(660,"eiot"))
    t.eq(dup,nil)
    t.eq(blocked.phase,"hold")
    t.eq(P.restart(j.row).phase,"hold")
    t.eq(P.restart(j.row).recovery_used,true)
  end,
  ["journal faults at each new revision always suppress unsaved proposals"] = function(t)
    for fail=1,3 do
      for _,how in ipairs({"before","after"}) do
        local saved,events=nil,0
        local j={compare_store=function(old,row)
          if old~=saved or (row.revision==fail and how=="before") then return false end
          saved=row.revision
          if saved==fail then error("lost reply") end
          return true
        end}
        local s=S.start("safe","roamless",F.start().profiles,j)
        local role="roamless"
        for n=0,2400,30 do
          if n==30 then role="eiot" end
          local event
          s,event=S.advance(j,s,F.sample(n,role))
          if event then events=events+1 role=event.would_try end
        end
        t.eq(events,fail==3 and 1 or 0)
        t.eq(s.reason,"restart_review")
      end
    end
  end,
}
