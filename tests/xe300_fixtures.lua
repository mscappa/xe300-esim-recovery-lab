-- Invented identities and virtual clocks only. No router observations.
local f = require("engine_fixtures")
local x = require("esim_autoswitch.xe300")
local policy = require("esim_autoswitch.xe300_recovery")
local F = {}

function F.start(source)
  return policy.begin("lab1", source or "eiot", {eiot=f.A, roamless=f.B})
end

function F.sample(t, active, state)
  local a = active ~= "roamless"
  local function plan()
    return {apn_verified=true, credit_verified=true, usable_until=f.T0 + 86400 * 2}
  end
  return {
    backup_disabled=true, capabilities={reconnect=true, modem_restart=true},
    completed=state and state.awaiting and {kind=state.awaiting, sent=state.sent,
      incident=state.incident, source=state.source} or nil,
    apn_role=active or "eiot", apn_mono=t, apn_matches=true,
    mono=t, wall=f.T0+t, clock_ok=true, device=f.merge(x, {}),
    exclusive=true, operator_idle=true, command_uncertain=false, journal_ready=true,
    cap_clear=true, return_verified=true, plans={eiot=plan(), roamless=plan()},
    traffic=false, bound=true, counters_valid=true, reg="roaming", ip=true,
    tcp1=false, tcp2=false, icmp=false, card_mono=t, card_verified=true,
    card={code=200, data={profile_list={
      {iccid=f.A, class=2, state=a and 1 or 0},
      {iccid=f.B, class=2, state=a and 0 or 1},
    }}},
  }
end

function F.run(source, seconds, change)
  local s, trace, active, repairs = F.start(source), {}, source, {}
  for t=0,seconds,30 do
    local o = F.sample(t, active, s)
    if change then change(o, t, s) end
    local event
    s, event = policy.step(s, o)
    if event and event.would_repair then
      repairs[#repairs+1] = {t,event.would_repair,event.source}
    elseif event then
      active = event.would_try
      trace[#trace+1] = {t, active}
    end
  end
  return trace, s, repairs
end
return F
