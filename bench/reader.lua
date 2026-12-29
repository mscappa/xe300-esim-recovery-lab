-- All system access lives here. Only fixed, bounded queries, never caller text.
local M = {}
local files = {
  model="/tmp/sysinfo/model", firmware="/etc/glversion", uptime="/proc/uptime",
  rx="/sys/class/net/wwan0/statistics/rx_bytes",
  tx="/sys/class/net/wwan0/statistics/tx_bytes",
}
local curl = "curl -q --noproxy '*' -s -4 --max-time 4 "
local function tcp(host)
  return curl .. "--interface 'if!wwan0' --head -o /dev/null -w '%{time_connect}' https://" .. host .. "/"
end
local commands = {
  bus="readlink -f /sys/class/net/wwan0/device",
  control="readlink -f /sys/class/usbmisc/cdc-wdm0/device",
  driver="readlink -f /sys/class/net/wwan0/device/driver",
  logical="ubus call network.interface.modem_1_1_2 status",
  ip4="ip -4 addr show dev wwan0", ip6="ip -6 addr show dev wwan0",
  modem="gl_modem -B 1-1.2 AT 'ATI'",
  lte="gl_modem -B 1-1.2 AT 'AT+CEREG?'",
  contexts="gl_modem -B 1-1.2 AT 'AT+CGDCONT?'",
  status=curl .. [[-H 'Content-Type: application/json' -d '{"txId":"1","method":"status","env":1}' http://127.0.0.1:3456/sdk/v1]],
  tcp1=tcp("1.1.1.1"), tcp2=tcp("8.8.8.8"),
  icmp="ping -I wwan0 -c 1 -W 3 1.1.1.1",
}
local tools = {"curl","gl_modem","ubus","ip","ping","timeout","readlink","sleep"}

local function read(key)
  local f=io.open(assert(files[key]),"r")
  if not f then return nil end
  local s=f:read(512)
  f:close()
  return s
end

-- Lua 5.1 pclose cannot tell us the command exit status.
local function capture(line)
  local f=io.popen("PATH=/usr/sbin:/usr/bin:/sbin:/bin; export PATH; (" ..
    line .. ") 2>/dev/null; printf '\\nexit=%s\\n' \"$?\"","r")
  if not f then return {} end
  local s=f:read(65537)
  f:close()
  if not s or #s>65536 then return {} end
  local out,rc=s:match("^(.*)\nexit=(%d+)\n$")
  return {out=out,rc=tonumber(rc)}
end

function M.open()
  local ok,json=pcall(require,"cjson.safe")
  local function decode(s)
    if not ok or type(s)~="string" then return nil end
    local success,v=pcall(json.decode,s)
    if success and type(v)=="table" then return v end
  end
  local function inventory()
    local result={json=ok}
    for _,tool in ipairs(tools) do
      result[tool]=capture("command -v "..tool).rc==0
    end
    return result
  end
  return {
    file=read, decode=decode, inventory=inventory,
    query=function(k) return capture("timeout -s KILL 6 "..assert(commands[k])) end,
    sleep=function(n)
      assert(n>=1 and n<=30 and n%1==0)
      return capture("sleep "..n).rc==0
    end,
  }
end
return M
