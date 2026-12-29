-- Pure replay only. Outputs are explanations and proposed roles, never engine
-- actions. No command runner, clock, service handle or writable store.
local util = require("esim_autoswitch.util")
local device = require("esim_autoswitch.xe300")
local esim = require("esim_autoswitch.io.esim")
local DEFAULT = "eiot"
local M = { DEFAULT_PROFILE = DEFAULT }
local FIRST, TRIAL, CONFIRM = 1200, 600, 180
local SAMPLE, GAP = 30, 45

local function finite(n)
  return type(n) == "number" and n >= 0 and n < math.huge
end

local function hold(s, reason)
  s.phase, s.reason, s.review_required = "hold", reason, true
  return s
end

-- Only a new, explicitly reviewed simulation starts armed. Never use a
-- missing or malformed restart record as permission to start over.
function M.begin(id, source, profiles)
  assert(util.valid_token(id) and (source == "eiot" or source == "roamless"))
  assert(type(profiles) == "table" and util.valid_iccid(profiles.eiot)
    and util.valid_iccid(profiles.roamless) and profiles.eiot ~= profiles.roamless)
  return {incident=id, source=source, phase="watch", attempts=0, profiles=util.deep_copy(profiles)}
end

function M.restart(record)
  local s = type(record) == "table" and util.deep_copy(record) or {}
  s.confirmed_default = nil
  return hold(s, "restart_review")
end

-- Reject sparse or extra rows before the upstream list parser. Both normal
-- profiles must be mapped by their complete string identifiers.
local function role(s, o)
  local r = o.card
  if type(r) ~= "table" or r.code ~= 200 or type(r.data) ~= "table"
    or o.card_mono ~= o.mono or o.card_verified ~= true then return nil end
  local list = r.data.profile_list
  if type(list) ~= "table" or not list[1] or not list[2] then return nil end
  for k, row in pairs(list) do
    if (k ~= 1 and k ~= 2) or type(row) ~= "table" or row.class ~= 2
      or (row.state ~= 0 and row.state ~= 1) then return nil end
  end
  local status = esim.parse_status(r)
  local active = util.esim_active(status)
  if not active then return nil end
  for _, p in ipairs(status.profiles) do
    if p.iccid ~= s.profiles.eiot and p.iccid ~= s.profiles.roamless then return nil end
  end
  if r.data.env ~= nil and (type(r.data.env) ~= "table" or r.data.env.iccid ~= active) then
    return nil
  end
  return active == s.profiles.eiot and "eiot" or "roamless"
end

-- Every result is synthetic and bound to the cellular interface. False means
-- a completed negative test. Missing results and test errors are unknown.
local function health(o)
  if o.traffic == true or o.tcp1 == true or o.tcp2 == true or o.icmp == true then
    return "up"
  end
  if o.traffic ~= false or o.bound ~= true or o.counters_valid ~= true then return "unknown" end
  if o.ip == false and o.reg == "none" then return "down" end
  if o.ip == true and (o.reg == "home" or o.reg == "roaming")
    and o.tcp1 == false and o.tcp2 == false and o.icmp == false then return "down" end
  return "unknown"
end

local function usable(p, now)
  return type(p) == "table" and p.credit_verified == true and p.apn_verified == true
    and finite(p.usable_until) and p.usable_until > now + 3600
end

local function ready(o, target)
  return o.clock_ok == true and finite(o.wall) and o.cap_clear == true
    and o.return_verified == true and o.journal_ready == true
    and type(o.plans) == "table" and usable(o.plans.eiot, o.wall)
    and (target == "eiot" or usable(o.plans.roamless, o.wall))
end

local function reset(s, why)
  s.since, s.samples, s.read, s.reason = nil, 0, nil, why
  return s
end

-- Only two matching fresh reads can confirm the final selection. A hold
-- with another reason never implies that EIOT was selected or data works.
local function finish_default(s)
  s.source, s.pending, s.read = DEFAULT, nil, nil
  s.confirmed_default = DEFAULT
  return hold(s, "eiot_confirmed")
end

local function confirm(s, o)
  if o.mono - s.sent > CONFIRM then return hold(s, "unconfirmed") end
  local active = role(s, o)
  if not active then return hold(s, "ambiguous_card") end
  if active == s.pending then
    if s.read and o.mono - s.read >= SAMPLE then
      if active == DEFAULT then return finish_default(s) end
      s.source, s.pending, s.read = active, nil, nil
      s.phase = "trial"
      return reset(s, "roamless_confirmed")
    end
    s.read = s.read or o.mono
  else
    if s.read then return hold(s, "unexpected_change") end
  end
  if o.mono - s.sent >= CONFIRM then return hold(s, "unconfirmed") end
  return s
end

function M.step(state, o)
  local s = util.deep_copy(state)
  if s.phase == "hold" then return s end
  if type(o) ~= "table" or not finite(o.mono) or (s.last and o.mono <= s.last) then
    return hold(s, "time_discontinuity")
  end
  if not device.matches(o.device) or o.exclusive ~= true or o.operator_idle ~= true
    or o.command_uncertain ~= false then return hold(s, "control_uncertain") end
  if s.last and o.mono - s.last > GAP then
    if s.phase == "confirm" or s.phase == "verify_default" then return hold(s, "confirmation_gap") end
    reset(s, "sample_gap")
  end
  s.last = o.mono
  -- The card can revert during the trial. Freeze proposals immediately.
  -- Only corroborate that observation, never compete with another controller.
  if s.phase == "verify_default" then
    if o.mono - s.read > GAP or role(s, o) ~= DEFAULT then
      return hold(s, "external_change_unconfirmed")
    end
    if o.mono - s.read >= SAMPLE then return finish_default(s) end
    return s
  end
  if s.phase == "trial" and o.card ~= nil and role(s, o) == DEFAULT then
    s.phase, s.read, s.reason = "verify_default", o.mono, "external_eiot_seen"
    return s
  end
  local result = health(o)
  if result == "up" then
    if s.attempts > 0 then return hold(s, "data_seen_review") end
    if o.card ~= nil and role(s, o) ~= s.source then return hold(s, "unexpected_card") end
    return reset(s, "data_seen")
  end
  if s.phase == "confirm" then return confirm(s, o) end
  if o.card ~= nil and role(s, o) ~= s.source then return hold(s, "unexpected_card") end
  if result ~= "down" then return reset(s, "unknown") end

  s.since = s.since or o.mono
  s.samples = (s.samples or 0) + 1
  local wait = s.phase == "trial" and TRIAL or FIRST
  local elapsed = o.mono - s.since
  if elapsed < wait - SAMPLE or s.samples < wait / SAMPLE then
    s.reason = "observing"
    return s
  end
  if o.card == nil then return hold(s, "missing_card") end
  -- A failed trial can only end on the designated default. Never rotate.
  local target = DEFAULT
  if s.phase == "watch" and s.source == DEFAULT then target = "roamless" end
  if not ready(o, target) then return hold(s, "preflight_failed") end
  s.read = s.read or o.mono
  if elapsed < wait or o.mono - s.read < SAMPLE then
    s.reason = "need_second_read"
    return s
  end
  if s.attempts >= 2 or (s.attempts == 1 and target ~= DEFAULT) then
    return hold(s, "attempt_limit")
  end
  s.attempts, s.phase, s.pending, s.sent = s.attempts + 1, "confirm", target, o.mono
  reset(s, "proposal")
  return s, {would_try=target, incident=s.incident, attempt=s.attempts}
end

return M
