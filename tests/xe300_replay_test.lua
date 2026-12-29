local decoder = require("esim_autoswitch.xe300_replay")
local policy = require("esim_autoswitch.xe300_recovery")
local F = require("xe300_fixtures")

local function recording(t)
  local function probe(host)
    return {mono=t, ifname="wwan0", host=host, outcome="timeout"}
  end
  return {
    context=F.sample(t), mono=t, ifname="wwan0", rx="1024\n", tx="3000",
    ip4={rc=0, out="2: wwan0 inet 192.0.2.1/24 scope global wwan0"},
    ip6={rc=0, out=""}, lte={rc=0, out="+CEREG: 2,5\r\nOK\r\n"},
    tcp1=probe("192.0.2.2"), tcp2=probe("198.51.100.2"), icmp=probe("203.0.113.2"),
  }
end

local function replay(change)
  local s, bytes = F.start(), nil
  for t=0,1800,30 do
    local r = recording(t)
    change(r,t)
    local o,e
    o,bytes = decoder.decode(r,bytes)
    o.completed = F.sample(t,"eiot",s).completed
    s,e = policy.step(s,o)
    if e and e.would_try then return t end
  end
  return nil
end

return {
  ["first counter sample establishes a baseline before qualifying"] = function(t)
    t.eq(replay(function() end),1230)
    t.eq(replay(function(r) r.lte.out="+CEREG: 2,3\nOK" r.ip4.out="" end),1230)
  end,
  ["counter reset, inbound bytes and missing interface break the evidence chain"] = function(t)
    for _,change in ipairs({
      function(r) r.rx="5" end, function(r) r.rx="1025" end,
      function(r) r.tx="invalid" end, function(r) r.ip4.rc=1 end,
      function(r) r.ip6.out="2: wwan0 inet6 2001:db8::1/64 scope global" end,
      function(r) r.lte.rc=137 end, function(r) r.rx=string.rep("9",400) end,
    }) do
      t.eq(replay(function(r,n) if n==900 then change(r) end end),nil)
    end
  end,
  ["duplicate, stale, unbound or unsuccessful test execution cannot qualify"] = function(t)
    for _,change in ipairs({
      function(r) r.tcp1.host=r.tcp2.host end, function(r) r.tcp2.ifname="eth0" end,
      function(r) r.mono=0 end, function(r) r.icmp.mono=0 end,
      function(r) r.tcp1.outcome="error" end, function(r) r.tcp2.outcome="reply" end,
      function(r) r.tcp1.host="example.org" end, function(r) r.tcp2=nil end,
    }) do t.eq(replay(change),nil) end
  end,
}
