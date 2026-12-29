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
    local sample = F.sample(t,active)
    if change then change(sample,t) end
    local event
    state,event = policy.step(state,sample)
    if event then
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

local first = "20:00 roamless"
local both = first .. ", 31:30 eiot"
local failures = 0
local function run(...) failures = failures + check(...) end

print("XE300 desktop replay | virtual mm:ss | synthetic data")
run("A. Connection recovers at the threshold","eiot","","data_seen",nil,
  function(o,t) if t >= 1200 then o.tcp2=true end end)
run("B. Both profiles fail","eiot",both,"eiot_confirmed",1950)
run("C. Start on Roamless","roamless","20:00 eiot","eiot_confirmed",1260)
run("D. Card reverts independently","eiot",first,"eiot_confirmed",1830,
  function(o,t) if t >= 1800 then o.card=F.sample(t,"eiot").card end end)
run("E. EIOT return never confirms","eiot",both,"unconfirmed",2070,
  function(o,t) if t > 1890 then o.card=F.sample(t,"roamless").card end end)
run("F. Roamless carries traffic","eiot",first,"data_seen_review",1350,
  function(o,t) if t >= 1350 then o.traffic=true end end)
run("G. EIOT no longer eligible","eiot",first,"preflight_failed",1860,
  function(o,t) if t >= 1500 then o.plans.eiot.credit_verified=false end end)

print("7 scenarios | " .. failures .. " failures | desktop simulation only")
if failures > 0 then os.exit(1) end
