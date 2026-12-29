local F = require("xe300_fixtures")
local session = require("esim_autoswitch.xe300_session")
local recovery = require("esim_autoswitch.xe300_recovery")
local profiles = F.start().profiles

local function store(fault, at)
  local j = {}
  function j.compare_store(expected, record)
    if (j.saved and j.saved.revision) ~= expected then return false end
    if record.revision == at and fault == "before" then return false end
    j.saved = record
    if record.revision == at and fault == "after" then error("simulated lost acknowledgement") end
    return true
  end
  return j
end

return {
  ["checkpoint precedes proposal and stale duplicate cannot advance"] = function(t)
    local j=store()
    local s=session.start("lab1","eiot",profiles,j)
    for n=0,1170,30 do s=session.advance(j,s,F.sample(n,"eiot",s)) end
    local next_state, event=session.advance(j,s,F.sample(1200))
    t.eq(event.would_try,"roamless")
    t.eq(j.saved,{incident="lab1",pending="roamless",attempts=1,revision=3})
    t.eq(next_state.attempts,1)
    local stale, duplicate=session.advance(j,s,F.sample(1200))
    t.eq(duplicate,nil)
    t.eq(stale.phase,"hold")
    t.eq(session.start("lab1","eiot",profiles,j).phase,"hold")
    t.eq(recovery.restart(j.saved).phase,"hold")
  end,
  ["lost writes and acknowledgements never leak a proposal"] = function(t)
    for at=0,4 do
      for _,fault in ipairs({"before","after"}) do
        local j,count,active=store(fault,at),0,"eiot"
        local s=session.start("lab1",active,profiles,j)
        for n=0,2400,30 do
          local event
          s,event=session.advance(j,s,F.sample(n,active,s))
          if event then active=event.would_try or active count=count+1 end
        end
        t.eq(count,math.max(0,at-1))
        t.eq(s.phase,"hold")
      end
    end
  end,
  ["inject one fault at each sample through confirmation in both directions"] = function(t)
    for _,source in ipairs({"eiot","roamless"}) do
      for at=0,1950,30 do
        for _,fault in ipairs({
          function(o) o.command_uncertain=true end, function(o) o.exclusive=false end,
          function(o) o.card.code=503 end, function(o) o.traffic=true end,
          function(o) o.tcp2=nil end, function(o) o.plans.eiot=nil end,
        }) do
          local events=F.run(source,3600,function(o,n) if n==at then fault(o) end end)
          t.ok(#events <= (source=="eiot" and 2 or 1))
          if events[1] then
            t.ok(events[1][1]>=1200)
            t.eq(events[1][2],source=="eiot" and "roamless" or "eiot")
          end
          if events[2] then
            t.ok(events[2][1]-events[1][1]>=690)
            t.eq(events[2][2],"eiot")
          end
          for _,event in ipairs(events) do t.ok(event[1]~=at) end
        end
      end
    end
  end,
}
