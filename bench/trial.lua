-- Phase 3 desktop harness. Only invented observations, no device I/O or
-- callbacks. The journal, modem and card are independent in-memory models.
local F=require("xe300_fixtures")
local session=require("esim_autoswitch.xe300_session")
local policy=require("esim_autoswitch.xe300_recovery")
local M={}
local cases={
  both=true, working=true, detached=true, lost_ack=true, lost_write=true,
  power_loss=true, fallback=true, rejected=true, reconnect=true, modem=true,
  return_failed=true, contention=true, budget=true, unavailable=true, stale=true,
  backup=true, duplicate=true, switched_no_reply=true, already_roamless=true,
  manual_stop=true, false_positive=true, late_data=true,
  outside_up=true, outside_restore=true, outside_both=true, outside_revert=true,
  outside_crash=true, outside_unconfirmed=true, outside_repeat=true,
}

function M.run(name)
  assert(cases[name],"choose a bundled scenario")
  local outside=name:match("^outside_")~=nil
  local active=(outside or name=="already_roamless") and "roamless" or "eiot"
  local saved,completion,change,online
  local trace={}
  local journal={}
  function journal.compare_store(expected,row)
    if (saved and saved.revision)~=expected or row.revision~=(expected or -1)+1 then return false end
    saved=row
    return not (name=="lost_write" and row.revision==3)
  end
  local s=session.start("trial",active,F.start().profiles,journal)
  local last=0
  local function stop(why)
    return {trace=table.concat(trace,","),last=last,reason=why,profile=active,
      confirmed=s.confirmed_default,online=online==true,revision=saved.revision}
  end
  for n=0,3600,30 do
    last=n
    if change then
      active=change
      change=nil
    end
    if outside then
      if n==150 or (name=="outside_revert" and n==870)
        or (name=="outside_unconfirmed" and n>780) then active="eiot" end
      if name=="outside_repeat" and n==450 then active="roamless" end
      online=n<150 or name=="outside_up" or (name=="outside_restore" and n>=870)
    end
    if name=="fallback" and n==1500 then active="eiot" end
    if name=="working" and active=="roamless" and n>=1350 then online=true end
    if name=="late_data" and n==1200 then online=true end
    local o=F.sample(n,active)
    o.completed,completion=completion,nil
    o.tcp1=online==true
    if name=="detached" then o.reg,o.ip="none",false end
    if name=="backup" then o.backup_disabled=false end
    if name=="false_positive" then o.tcp2=true end
    if name=="contention" and n==900 then o.exclusive=false end
    if name=="budget" and n>=1800 then o.plans.eiot.credit_verified=false end
    if name=="stale" and n==1200 then o.card_mono=0 end
    if name=="manual_stop" and n==1170 then return stop("operator_stop") end
    if name=="unavailable" and n==1200 then return stop("offline_selection_unverified") end
    local prior,event=s
    s,event=session.advance(journal,s,o)
    if event then
      -- Verify the saved intent and source once more before model dispatch.
      if saved.revision~=s.revision or saved.incident~=event.incident or
        active~=s.source or saved.pending~=event.would_try or saved.repair~=event.would_repair then
        return stop("intent_mismatch")
      end
      if outside then
        assert(saved.recovery_used and saved.adopted.from=="roamless" and saved.adopted.to=="eiot")
      end
      if (name=="power_loss" and saved.revision==3) or name=="outside_crash" then
        s=policy.restart(saved)
        return stop(s.reason)
      end
      if name=="duplicate" then
        local blocked,again=session.advance(journal,prior,o)
        assert(blocked.review_required and not again)
      end
      local kind=event.would_repair or event.would_try
      trace[#trace+1]=n.." "..kind
      if event.would_repair then
        if name=="reconnect" or (name=="modem" and kind=="modem_restart") then online=true end
        if name~="lost_ack" then
          completion={kind=kind,sent=n,source=active,incident=event.incident}
        end
      else
        if name=="rejected" then return stop("selection_rejected") end
        if name=="switched_no_reply" then
          active=kind
          return stop("unknown_outcome")
        end
        if name~="return_failed" or kind~="eiot" then change=kind end
      end
    end
    if s.review_required then return stop(s.reason) end
  end
  return stop("observation_end")
end
return M
