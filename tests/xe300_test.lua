local x = require("esim_autoswitch.xe300")
local modem = require("esim_autoswitch.io.modem")
local f = require("engine_fixtures")

return {
  ["lab configuration refuses activation and real probes"] = function(t)
    local c = {enabled=true,probe=true}
    local errors = 0
    x.restrict(c, {hardware=x.id,enabled="1"}, function() errors=errors+1 end)
    t.eq(errors,1)
    t.eq(c.enabled,false)
    t.eq(c.probe,false)
    t.eq(c.bus,x.bus)
    t.eq(c.ifname,x.ifname)
  end,
  ["no command, modem or profile activation endpoints"] = function(t)
    local e = require("esim_autoswitch.io.esim")
    t.eq(e.new,nil)
    t.eq(e.enable,nil)
    t.eq(modem.new,nil)
    t.eq(e.URL,nil)
    t.eq(e.curl,nil)
  end,
  ["LTE-only recorded replies preserve denied and searching states"] = function(t)
    for code, expected in pairs({[0]="none","home","none","none",[5]="roaming"}) do
      t.eq(modem.ec25_registration(x, {rc=0, out="+CEREG: 2,"..code.."\r\nOK\r\n"}), expected)
    end
  end,
  ["incomplete or unknown LTE readings are never an outage"] = function(t)
    for _, out in ipairs({"+CEREG: 2,0", "+CEREG: 2,3\nERROR", "+CEREG: 2,4\nOK",
      "+CEREG: 2,3\n+CEREG: 2,1\nOK", "+CEREG: 9,0\nOK", "OK"}) do
      t.eq(modem.ec25_registration(x, {rc=0, out=out}), nil)
    end
    local reply = {rc=0, out="+CEREG: 2,3\nOK"}
    t.eq(modem.ec25_registration(f.merge(x, {firmware="4.8.5"}), reply), nil)
    t.eq(modem.ec25_registration(f.merge(x, {bus="other"}), reply), nil)
  end,
}
