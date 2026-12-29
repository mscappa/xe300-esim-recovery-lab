-- All data arrives as in-memory fixtures. No command or device access.
local modem = require("esim_autoswitch.io.modem")
local util = require("esim_autoswitch.util")
local x = require("esim_autoswitch.xe300")
local M = {}

local function address(r, family)
  if type(r) ~= "table" or r.rc ~= 0 or type(r.out) ~= "string" then return nil end
  if family == 4 then return r.out:find(" inet ",1,true) ~= nil end
  for line in r.out:gmatch("[^\n]+") do
    if line:find(" inet6 ",1,true) and line:find(" scope global",1,true) then return true end
  end
  return false
end

local function count(v)
  if type(v) == "string" and v:match("^%s*%d+%s*$") then return tonumber(v) end
end

local function counter_ok(n)
  return type(n) == "number" and n >= 0 and n < 2^53 and n == math.floor(n)
end

local function result(p, t)
  if type(p) ~= "table" or p.mono ~= t or p.ifname ~= x.ifname
    or not util.valid_ipv4(p.host) then return nil end
  if p.outcome == "reply" then return true end
  if p.outcome == "timeout" then return false end
  return nil
end

-- previous is the last returned counter sample. A rollover or missing baseline
-- must rebuild evidence. Conservatively veto switching on any received bytes.
function M.decode(snapshot, previous)
  local o = util.deep_copy(snapshot.context)
  o.reg = modem.ec25_registration(o.device, snapshot.lte)
  local v4, v6 = address(snapshot.ip4,4), address(snapshot.ip6,6)
  o.ip = nil
  if v4 == false and v6 == false then o.ip = false end
  -- IPv4-only test targets cannot establish an IPv6 outage.
  if v4 == true and v6 == false then o.ip = true end
  local bytes = {rx=count(snapshot.rx), tx=count(snapshot.tx)}
  if bytes and (not counter_ok(bytes.rx) or not counter_ok(bytes.tx)) then bytes = nil end
  o.counters_valid = bytes ~= nil and type(previous) == "table"
    and counter_ok(previous.rx) and counter_ok(previous.tx)
    and bytes.rx >= previous.rx and bytes.tx >= previous.tx
  o.traffic = nil
  if o.counters_valid then o.traffic = bytes.rx > previous.rx end
  o.tcp1, o.tcp2 = result(snapshot.tcp1, o.mono), result(snapshot.tcp2, o.mono)
  o.icmp = result(snapshot.icmp, o.mono)
  o.bound = snapshot.ifname == x.ifname and snapshot.mono == o.mono
  if o.tcp1 ~= nil and o.tcp2 ~= nil and snapshot.tcp1.host == snapshot.tcp2.host then
    o.bound = false
  end
  return o, bytes
end
return M
