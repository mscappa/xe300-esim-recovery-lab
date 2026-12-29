-- Exercise the single file as delivered. No device, subprocess or network.
local bundle=assert(loadfile("bench/xe300.lua"))
local count,report=0,print
local function fake(text)
  return {read=function(_,n) return text:sub(1,n) end,close=function() end}
end
local function run(mode,fault,expect)
  count=count+1
  local t,lines,at,sdk,tcp,calls=0,{},0,0,0,0
  local a,b="89000000000000000011","89000000000000000022"
  local stop={}
  arg={mode}
  print=function(s) lines[#lines+1]=s end
  os.exit=function(code) stop.code=code error(stop) end
  os.execute=function() error("unexpected command") end
  io.open=function(path,access)
    calls=calls+1
    assert(access=="r")
    if path=="/tmp/sysinfo/model" then return fake(fault=="ax" and "GL-XE3000" or "GL.iNet GL-XE300 (NOR/NAND)") end
    if path=="/etc/glversion" then return fake(fault=="version" and "4.3.32" or "4.3.31\n") end
    if path=="/proc/uptime" then return fake(t..".0 1.0") end
    if path:find("rx_bytes$") and fault=="rx" then return fake(t.."") end
    assert(path:match("wwan0/statistics/[rt]x_bytes$"))
    return fake("100\n")
  end
  package.loaded["cjson.safe"]=nil
  package.preload["cjson.safe"]=function()
    if fault=="json" then error("no decoder") end
    return {decode=function(raw)
      if raw=="link" then return {device=fault=="link" and "eth0" or "wwan0",l3_device=fault=="conflict" and "eth0" or nil} end
      if raw~="card" then return nil end
      local first=fault~="roamless" and not (fault=="switch" and t>=150)
      if fault=="bounce" then first=t~=150 end
      if fault=="fallback" or fault=="restored" or fault=="repeat" then
        first=t>=150 and (fault~="repeat" or t<300)
      end
      local pair={
        {class=2,iccid=a,state=first and 1 or 0,sp_name="BICS",nk_name="PRIVATE"},
        {class=2,iccid=b,state=first and 0 or 1,sp_name="Roamless"}}
      if fault=="both" then pair[2].state=1 end
      if fault=="class" and t==150 then pair[1].class=1 end
      if fault=="extra" then pair[3]=pair[2] end
      if fault=="same" then pair[2].iccid=a end
      if fault=="label" then pair[1].sp_name="PRIVATE" end
      if fault=="sparse" then pair[1]=nil end
      if fault=="changed" and t>0 then pair[2].iccid="89000000000000000033" end
      if fault=="reorder" and t>0 then pair[1],pair[2]=pair[2],pair[1] end
      local env=fault=="env" and {iccid=b} or nil
      return {code=200,data={env=env,profile_list=pair}}
    end}
  end
  io.popen=function(line,access)
    calls=calls+1
    assert(access=="r" and not line:find("enable") and not line:find("reboot"))
    local function reply(s,rc) return fake(s.."\nexit="..(rc or 0).."\n") end
    if line:find("command %-v ") then
      return reply("",fault=="curl" and line:find("command %-v curl") and 1 or 0)
    end
    if line:find("sleep 30",1,true) then
      t=t+(fault=="gap" and 60 or 30)
      return reply("")
    end
    assert(line:find("timeout -s KILL 6 ",1,true))
    if line:find("readlink") then
      if line:find("/driver") then return reply("/usb/qmi_wwan") end
      if fault=="bus" and line:find("usbmisc") then return reply("/other") end
      return reply("/usb/1-1.2/1-1.2:1.4\n")
    end
    if line:find("ubus call") then return reply("link") end
    if line:find("gl_modem") then
      at=at+1
      if line:find("'ATI'",1,true) then return reply(fault=="modem" and "unknown\nOK" or "EC25AF\nOK") end
      if line:find("CGDCONT?",1,true) then return reply('+CGDCONT: 1,"IP","PRIVATE"\nOK') end
      assert(line:find("CEREG?",1,true))
      return reply(fault=="detach" and "+CEREG: 2,3\nOK" or "+CEREG: 2,5\nOK")
    end
    if line:find("sdk/v1",1,true) then
      if fault=="delay" then t=t+31 end
      sdk=sdk+1
      assert(line:find('"method":"status"',1,true) and line:find("127.0.0.1",1,true))
      if fault=="large" then return fake(string.rep("X",65537)) end
      if fault=="silent" then return reply("card",28) end
      return reply("card")
    end
    if line:find("ip %-4") then return reply(fault=="detach" and "" or "1: wwan0 inet 192.0.2.1/24") end
    if line:find("ip %-6") then return reply(fault=="dual" and " inet6 PRIVATE scope global" or "") end
    assert(mode=="watch-probes")
    if line:find("ping -I wwan0",1,true) then return reply("100% packet loss",1) end
    assert(line:find("--interface 'if!wwan0'",1,true))
    tcp=tcp+1
    if fault=="healthy" or (fault=="restored" and t>=210) then return reply("0.001",0) end
    return reply("0.000",fault=="probe_error" and 45 or 28)
  end
  local ok,err=pcall(bundle)
  assert(ok or err==stop)
  local log=table.concat(lines,"\n")
  assert(not log:find("PRIVATE") and not log:find(a) and not log:find(b) and not log:find("192.0.2",1,true))
  assert(log:find(expect,1,true),tostring(fault).." expected "..expect.." got "..log:sub(-180))
  if mode~="watch-probes" then assert(tcp==0) end
  if mode=="status" and not fault then assert(log:find("profiles=2 selected_rows=1 active=eiot")) end
  if fault=="label" then assert(log:find("profiles=2 selected_rows=1 active=unknown")) end
  if mode=="inspect" or expect=="preflight_blocked" then assert(at==0 and sdk==0) end
  if expect=="execution disabled" then assert(calls==0) end
  if fault=="switch" or fault=="fallback" or fault=="restored" or fault=="repeat" then
    local direction=fault=="switch" and "eiot to=roamless" or "roamless to=eiot"
    assert(log:find("OBSERVED adopted from="..direction.." cause=unknown",1,true))
    if fault=="fallback" then
      assert(t==810 and log:find("would_select_roamless") and not log:find("would_reconnect"))
    else
      assert(not log:find("would_"))
    end
  elseif fault=="bounce" or fault=="class" then
    assert(not log:find("OBSERVED adopted") and not log:find("would_"))
  elseif expect=="selection_boundary" then
    assert(log:find("+630s ",1,true) and log:find("+930s ",1,true) and log:find("+1230s ",1,true))
    assert(log:find("would_reconnect") and log:find("would_modem_restart"))
    assert(log:find(fault=="roamless" and "would_select_eiot" or "would_select_roamless"))
    assert(t==1230)
  elseif expect=="stop=limit" then assert(not log:find("would_")) end
end
run(nil,nil,"execution disabled")
for _,arg in ipairs({"enable","execute","install","--force","status;exit"}) do run(arg,nil,"execution disabled") end
run("inspect",nil,"inventory_only")
run("status",nil,"status_only")
for _,f in ipairs({"ax","version","json","link","bus","conflict"}) do run("status",f,"preflight_blocked") end
run("status","modem","modem_unconfirmed")
run("status","delay","sample_timeout")
run("watch-probes","curl","probes_unavailable")
run("status","curl","missing_status_client")
for _,f in ipairs({"both","extra","same","label","sparse","silent","env","large"}) do
  run("status",f,"card_unconfirmed")
end
run("watch","switch","stop=limit")
run("watch","changed","profile_pair_changed")
run("watch","class","card_unconfirmed")
run("watch","bounce","external_change_unconfirmed")
run("watch-probes","fallback","selection_boundary")
run("watch-probes","restored","external_data_seen")
run("watch-probes","repeat","competing_change")
run("watch","gap","clock_or_gap")
run("watch","detach","selection_boundary")
run("watch",nil,"stop=limit")
for _,f in ipairs({"dual","healthy","rx","probe_error"}) do run("watch-probes",f,"stop=limit") end
for _,f in ipairs({"both_down","roamless","reorder"}) do run("watch-probes",f,"selection_boundary") end
report(count.." bundle checks passed | synthetic system I/O")
