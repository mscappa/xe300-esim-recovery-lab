-- Desktop-only guided scenarios. Accepts no files, URLs or device data.
package.path = "src/?.lua;tests/?.lua"
package.cpath = ""
local F = require("xe300_fixtures")
local policy = require("esim_autoswitch.xe300_recovery")

local function time(t)
  return string.format("%02d:%02d", math.floor(t/60), t%60)
end

-- The simulated card follows proposals on the next sample unless a case
-- injects a different observation. Keep watching for a full simulated day.
local function check(name, start, expected, outcome, finished, change)
  local observed, state, active = {}, F.start(start), start
  local stopped
  for t = 0,86400,30 do
    local sample = F.sample(t,active,state)
    if change then change(sample,t) end
    local event
    state,event = policy.step(state,sample)
    if event and event.would_repair then
      observed[#observed+1] = time(t) .. " " .. event.would_repair
    elseif event then
      active = event.would_try
      observed[#observed+1] = time(t) .. " " .. active
    end
    if state.review_required then stopped = stopped or t end
  end
  local trace = table.concat(observed,", ")
  local ok = trace == expected and state.reason == outcome and stopped == finished
    and (state.confirmed_default == "eiot") == (outcome == "eiot_confirmed")
  print(string.format("%s  %s", ok and "PASS" or "FAIL",name))
  print("  " .. (trace == "" and "no proposal" or trace) .. " | " .. state.reason
    .. (stopped and (" | review at " .. time(stopped)) or ""))
  if not ok then
    print("  expected " .. expected .. " | " .. outcome .. " | " .. (finished and time(finished) or "no hold"))
    return 1
  end
  return 0
end

local local_steps = "10:00 reconnect, 15:00 modem_restart"
local first = local_steps .. ", 20:00 roamless"
local both = first .. ", 31:30 eiot"
local failures = 0
local function run(...) failures = failures + check(...) end

print("XE300 desktop replay | virtual mm:ss | synthetic data")
run("A. Connection recovers at the threshold","eiot",local_steps,"data_seen_review",1200,
  function(o,t) if t >= 1200 then o.tcp2=true end end)
run("B. Both profiles fail","eiot",both,"eiot_confirmed",1950)
run("C. Start on Roamless","roamless",local_steps .. ", 20:00 eiot","eiot_confirmed",1260)
run("D. Card reverts independently","eiot",first,"eiot_confirmed",1830,
  function(o,t) if t >= 1800 then o.card=F.sample(t,"eiot").card end end)
run("E. EIOT return never confirms","eiot",both,"unconfirmed",2070,
  function(o,t) if t > 1890 then o.card=F.sample(t,"roamless").card end end)
run("F. Roamless carries traffic","eiot",first,"data_seen_review",1350,
  function(o,t) if t >= 1350 then o.traffic=true end end)
run("G. EIOT no longer eligible","eiot",first,"preflight_failed",1860,
  function(o,t) if t >= 1500 then o.plans.eiot.credit_verified=false end end)

run("H. Current session recovers","eiot","10:00 reconnect","data_seen_review",630,
  function(o,t) o.tcp1=t>=630 end)
run("I. Network Backup status unknown","eiot","","control_uncertain",0,
  function(o) o.backup_disabled=nil end)
run("J. Missing acknowledgment","eiot","10:00 reconnect","repair_uncertain",630,
  function(o) o.completed=nil end)
run("K. Roamless re-enabled independently with data","eiot","","external_data_seen",270,
  function(o,t)
    o.configured_apn="roamless"
    o.apn_matches=nil
    if t>=240 then o.card=F.sample(t,"roamless").card o.tcp1=true end
  end)

-- Model an external selection at 02:30. Let the card follow proposals
-- again after the first recovery, unless a second change is injected.
local function external(o,t)
  if t<150 then o.traffic=true
  elseif t<=780 then o.card=F.sample(t,"eiot").card end
end
run("L. Working external EIOT stays selected","roamless","","external_data_seen",180,
  function(o,t) external(o,t) o.tcp1=true end)
run("M. Recover Roamless once after external EIOT","roamless","13:00 roamless","data_seen_review",870,
  function(o,t) external(o,t) if t>=870 then o.traffic=true end end)
run("N. Both fail after external EIOT","roamless","13:00 roamless, 24:30 eiot","eiot_confirmed",1530,external)
run("O. Card reverts again after recovery","roamless","13:00 roamless","eiot_confirmed",900,
  function(o,t) external(o,t) if t>=870 then o.card=F.sample(t,"eiot").card end end)

print("15 scenarios | " .. failures .. " failures | desktop simulation only")
if failures > 0 then os.exit(1) end
