-- Pure replay only. Outputs are explanations and proposed roles, never engine
-- actions. No command runner, clock, service handle or writable store.
local util = require("esim_autoswitch.util")
local device = require("esim_autoswitch.xe300")
local esim = require("esim_autoswitch.io.esim")
local DEFAULT = "eiot"
local M = { DEFAULT_PROFILE = DEFAULT }
local FIRST, TRIAL, CONFIRM = 1200, 600, 180
local SAMPLE, GAP, EXTERNAL_WAIT = 30, 45, 600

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
  return {incident=id, source=source, phase="watch", attempts=0, revision=0, profiles=util.deep_copy(profiles)}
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
  s.validated = nil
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
      if s.data_during_confirmation then return hold(s, "data_seen_review") end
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

-- One incident has two independent budgets: at most one of each local
-- repair and at most two profile selections. A break in outage evidence
-- restarts observation but cannot replenish either budget.
local function milestone(s)
  if s.phase == "external" then return EXTERNAL_WAIT end
  if s.phase == "trial" then return TRIAL end
  if not s.reconnect then return 600, "reconnect" end
  if not s.modem_restart then return 900, "modem_restart" end
  return FIRST
end

local function inspect(s, o)
  local active = role(s, o)
  local apn = "unknown"
  if active and o.apn_role == active and o.apn_mono == o.mono then
    if o.apn_matches == true then apn = "matched" end
    if o.apn_matches == false then apn = "mismatch" end
  end
  -- A configured APN label, a registered modem and working data are
  -- different observations. Never infer a profile from the APN.
  s.check = {profile=active, apn=apn, registration=o.reg, data=health(o)}
  return s.check.data
end

-- Adapt upstream's "adopted" event and seed recovery latch to a fixed
-- pair of Normal Profiles. A change says nothing about who initiated it.
-- A trusted previous reading is essential: startup is not a transition.
local function observe_change(s, active, now)
  if not s.observed or now - s.observed > GAP then return hold(s, "no_recent_baseline") end
  if s.adopted or s.revision > 0 or s.awaiting then return hold(s, "competing_change") end
  reset(s, "external_seen")
  s.phase, s.candidate, s.read = "verify_change", active, now
  return s
end

local function adopt(s, active, now)
  if not active or active ~= s.candidate or now - s.read > GAP then
    return hold(s, "external_change_unconfirmed")
  end
  if now - s.read < SAMPLE then return s end
  s.adopted = {kind="adopted", from=s.source, to=active, at=now}
  s.phase, s.source, s.candidate = "external", active, nil
  s.revision = s.revision + 1
  return reset(s, "adopted")
end

function M.step(state, o)
  local s = util.deep_copy(state)
  if s.phase == "hold" then return s end
  if type(o) ~= "table" or not finite(o.mono) or (s.last and o.mono <= s.last) then
    return hold(s, "time_discontinuity")
  end
  if not device.matches(o.device) or o.exclusive ~= true or o.operator_idle ~= true
    or o.backup_disabled ~= true or o.command_uncertain ~= false then return hold(s, "control_uncertain") end
  if s.last and o.mono - s.last > GAP then
    if s.phase == "confirm" or s.phase == "verify_default" then return hold(s, "confirmation_gap") end
    if s.phase == "verify_change" or s.phase == "external" then return hold(s, "external_gap") end
    reset(s, "sample_gap")
  end
  s.last = o.mono
  local result = inspect(s, o)
  local active = s.check.profile
  -- The card can revert during the trial. Freeze proposals immediately.
  -- Only corroborate that observation, never compete with another controller.
  if s.phase == "verify_default" then
    if o.mono - s.read > GAP or active ~= DEFAULT then
      return hold(s, "external_change_unconfirmed")
    end
    if o.mono - s.read >= SAMPLE then return finish_default(s) end
    return s
  end
  if s.phase == "trial" and o.card ~= nil and active == DEFAULT then
    s.phase, s.read, s.reason = "verify_default", o.mono, "external_eiot_seen"
    return s
  end
  if s.phase == "confirm" then
    if result == "up" then s.data_during_confirmation = true end
    return confirm(s, o)
  end
  if s.phase == "verify_change" then
    adopt(s, active, o.mono)
    if s.phase ~= "external" then return s end
  elseif s.phase == "watch" and active and active ~= s.source then
    return observe_change(s, active, o.mono)
  end
  if s.phase == "external" and active ~= s.source then
    return hold(s, active and "competing_change" or "external_card_missing")
  end
  if active == s.source then s.observed = o.mono end
  if result == "up" then
    if s.phase == "external" then return hold(s, "external_data_seen") end
    if s.revision > 0 then return hold(s, "data_seen_review") end
    if o.card ~= nil and active ~= s.source then return hold(s, "unexpected_card") end
    return reset(s, "data_seen")
  end
  if o.card ~= nil and active ~= s.source then return hold(s, "unexpected_card") end
  if s.awaiting then
    -- Require a matching completed operation, never assume a timeout
    -- means success or resend a request with an unknown result.
    local ack = o.completed
    if type(ack) ~= "table" or ack.kind ~= s.awaiting or ack.sent ~= s.sent
      or ack.incident ~= s.incident or ack.source ~= s.source
      or o.mono - s.sent > CONFIRM then return hold(s, "repair_uncertain") end
    s.awaiting, s.settled = nil, o.mono
  end
  if result ~= "down" then return reset(s, "unknown") end

  s.since = s.since or o.mono
  s.samples = (s.samples or 0) + 1
  local elapsed = o.mono - s.since
  if s.phase == "watch" and not s.validated then
    if elapsed < 300 or s.samples < 11 then
      s.reason = "native_retries"
      return s
    end
    s.validated, s.reason = o.mono, "outage_validated"
    return s
  end
  local wait, repair = milestone(s)
  if elapsed < wait - SAMPLE or s.samples < wait / SAMPLE
    or (s.settled and o.mono - s.settled < 240) then
    s.reason = "observing"
    return s
  end
  if o.card == nil then return hold(s, "missing_card") end
  -- A failed trial can only end on the designated default. Never rotate.
  local target = DEFAULT
  if s.phase == "external" then
    -- Only the previously observed role is a recovery target. A trial may
    -- still make one safety return to EIOT, never another recovery cycle.
    if s.recovery_used or s.attempts ~= 0 then return hold(s, "recovery_spent") end
    target = s.adopted.from
  elseif s.phase == "watch" and s.source == DEFAULT then
    target = "roamless"
  end
  if not ready(o, target) then return hold(s, "preflight_failed") end
  if repair and not usable(o.plans[s.source], o.wall) then
    -- A depleted Roamless plan cannot be repaired by resetting a modem.
    -- Preserve the guarded 20-minute escape to funded EIOT.
    s.reconnect, s.modem_restart, s.read = s.reconnect or "skipped", "skipped", nil
    s.reason = "source_ineligible"
    return s
  end
  if repair and s.check.apn == "mismatch" then return hold(s, "apn_review") end
  if repair and (type(o.capabilities) ~= "table" or o.capabilities[repair] ~= true) then
    return hold(s, "unverified_repair")
  end
  s.read = s.read or o.mono
  if elapsed < wait or o.mono - s.read < SAMPLE
    or (s.phase == "watch" and s.sent and o.mono - s.sent < 300) then
    s.reason = "need_second_read"
    return s
  end
  if repair then
    s.revision, s[repair], s.sent = s.revision + 1, o.mono, o.mono
    s.awaiting, s.reason, s.read = repair, "repair_proposal", nil
    return s, {would_repair=repair, source=s.source, incident=s.incident, sent=o.mono}
  end
  if s.attempts >= 2 or (s.attempts == 1 and target ~= DEFAULT) then
    return hold(s, "attempt_limit")
  end
  if s.phase == "external" then s.recovery_used = true end
  s.revision = s.revision + 1
  s.attempts, s.phase, s.pending, s.sent = s.attempts + 1, "confirm", target, o.mono
  reset(s, "proposal")
  return s, {would_try=target, incident=s.incident, attempt=s.attempts}
end

return M
