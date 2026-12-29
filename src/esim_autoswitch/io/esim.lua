-- Read-only parser for synthetic in-memory replies. No service client.
local M = {}
local function text(v)
  if type(v) == "string" then
    return v
  end
  return nil
end

-- One card row in the engine's shape, or nil when the row is not an object or its state is not 0 (inactive) or
-- 1 (active): a row of unknown state could hide a second active profile.
local function row(raw)
  if type(raw) ~= "table" then
    return nil
  end
  local state = type(raw.state) ~= "boolean" and tonumber(raw.state) or nil
  if state ~= 0 and state ~= 1 then
    return nil
  end
  local nick, sp = text(raw.nk_name), text(raw.sp_name)
  return {
    iccid = text(raw.iccid),
    class = tonumber(raw.class),
    name = (nick and nick ~= "") and nick or sp,
    active = state == 1,
  }
end

-- The first 3 digits of env.imsi when env describes the active profile and the IMSI is 14-15 digits, else nil.
local function home_mcc(env, active)
  if type(env) ~= "table" or active == nil or text(env.iccid) ~= active then
    return nil
  end
  local imsi = text(env.imsi)
  if imsi == nil or not imsi:match("^%d+$") or #imsi < 14 or #imsi > 15 then
    return nil
  end
  return imsi:sub(1, 3)
end

-- The status reply's data as {active, home_mcc, profiles}, or nil.
function M.parse_status(reply)
  local data = type(reply) == "table" and reply.data or nil
  local list = type(data) == "table" and data.profile_list or nil
  if type(list) ~= "table" then
    return nil
  end
  local profiles, active, count = {}, nil, 0
  for i = 1, #list do
    local r = row(list[i])
    if r == nil then
      return nil
    end
    profiles[i] = r
    if r.active then
      active, count = r.iccid, count + 1
    end
  end
  if count ~= 1 then
    active = nil
  end
  return { active = active, home_mcc = home_mcc(data.env, active), profiles = profiles }
end

return M
