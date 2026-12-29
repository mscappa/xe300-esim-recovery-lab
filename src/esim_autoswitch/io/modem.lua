-- Decode recorded LTE text only. No serial or command interface.
local M = {}
-- The text after "<prefix>" on the first line that starts with it, or nil.
function M.payload(out, prefix)
  if type(out) ~= "string" then
    return nil
  end
  for raw in (out .. "\n"):gmatch("([^\n]*)\n") do
    local line = raw:gsub("\r$", "")
    if line:sub(1, #prefix) == prefix then
      return (line:sub(#prefix + 1):gsub("^%s+", ""))
    end
  end
  return nil
end

-- "+CEREG: <n>,<stat>[,...]" and "+C5GREG: <n>,<stat>[,...]". Only the codes in the module's own <stat> tables
-- count: Quectel RG520N&RG525F&RG5x0F&RM5x0N Series AT Commands Manual V1.1, 5.4 AT+CEREG (p. 80) and 5.5
-- AT+C5GREG (p. 82):
--   both:   0 not registered, not searching; 1 home; 2 not registered, searching; 3 denied; 4 unknown; 5 roaming
--   C5GREG: 8 registered for emergency services only
-- So 1 is home, 5 roaming, 0/2/3 none, C5GREG's 8 limited (never none: the setup-profile rule, seed.dead, reads it
-- as unknown, while the outage rule, policy.service, counts it as out). 4 ("unknown") and every code the table does
-- not list are nil: unknown, so they never advance a timer. A reply without a numeric stat is nil. Both fields must
-- be whole numeric tokens, the stat ended by a comma or the line's end ("2,3garbage" is nil); a line that ends in
-- a comma ("2,0,") is nil.
local STAT = {
  CEREG = { [0] = "none", [1] = "home", [2] = "none", [3] = "none", [5] = "roaming" },
  C5GREG = { [0] = "none", [1] = "home", [2] = "none", [3] = "none", [5] = "roaming", [8] = "limited" },
}

local function stat_of(payload)
  if type(payload) ~= "string" then
    return nil
  end
  local stat, rest = payload:match("^%d+%s*,%s*(%d+)(.*)$")
  if stat == nil or not (rest:match("^%s*$") or rest:match("^%s*,")) or payload:match(",%s*$") then
    return nil
  end
  return tonumber(stat)
end

-- parse_reg(payload, query) -> "home" | "roaming" | "none" | "limited" | nil. query: "CEREG" (default) or "C5GREG".
function M.parse_reg(payload, query)
  local stat = stat_of(payload)
  return stat ~= nil and STAT[query or "CEREG"][stat] or nil
end

-- Whether a run {rc, out} is a completed AT command: exit 0 and "OK" as the last non-blank line.
function M.completed(r)
  if type(r) ~= "table" or r.rc ~= 0 or type(r.out) ~= "string" then
    return false
  end
  local last = nil
  for line in r.out:gmatch("[^\n]+") do
    local l = (line:gsub("%s+$", ""))
    if l ~= "" then
      last = l
    end
  end
  return last == "OK"
end

-- Decode a recorded LTE response only. The EC25 does not require a 5G
-- registration result. This path never calls run or opens a serial device.
function M.ec25_registration(device, reply)
  if not require("esim_autoswitch.xe300").matches(device) or not M.completed(reply) then
    return nil
  end
  local _, count = reply.out:gsub("%+CEREG:", "")
  if count ~= 1 then return nil end -- unsolicited report mixed with response
  local payload = M.payload(reply.out, "+CEREG:")
  if not payload or not payload:match("^[012]%s*,") then return nil end
  return M.parse_reg(payload, "CEREG")
end

return M
