-- Offline incident protocol. A mock journal must atomically insert a new
-- incident or advance its exact expected revision. No OS store or
-- actuator exists here. Never persist a profile identifier in the journal.
local policy = require("esim_autoswitch.xe300_recovery")
local M = {}

local function save(journal, state, expected)
  if type(journal) ~= "table" or type(journal.compare_store) ~= "function" then return false end
  local record = {incident=state.incident, attempts=state.attempts, pending=state.pending,
    revision=state.revision, repair=state.awaiting, recovery_used=state.recovery_used}
  if state.adopted then
    record.adopted = {from=state.adopted.from, to=state.adopted.to, at=state.adopted.at}
  end
  local ok, stored = pcall(journal.compare_store, expected, record)
  return ok and stored == true
end

function M.start(id, source, profiles, journal)
  local state = policy.begin(id, source, profiles)
  if not save(journal, state, nil) then return policy.restart(state) end
  return state
end

function M.advance(journal, state, observation)
  local next_state, proposal = policy.step(state, observation)
  -- Checkpoint adoption as well as each intent. A lost write or duplicate
  -- never exposes a proposal. Restart cannot restore an unused attempt.
  if next_state.revision ~= state.revision and not save(journal, next_state, state.revision) then
    return policy.restart(next_state)
  end
  return next_state, proposal
end
return M
