-- Observation and what-if preview only. No real command or plan adapter.
local x=require("esim_autoswitch.xe300")
local util=require("esim_autoswitch.util")
local modem=require("esim_autoswitch.io.modem")
local replay=require("esim_autoswitch.xe300_replay")
local session=require("esim_autoswitch.xe300_session")
local M={}
local function yes(v) return v and "yes" or "no" end
local function trim(v) return (v or ""):match("^%s*(.-)%s*$") end
local function now(r)
  return tonumber((r.file("uptime") or ""):match("^(%d+)"))
end
local function output(r,k)
  local reply=r.query(k)
  if reply.rc==0 then return reply.out end
end

-- Only closed categories leave this process. Keep the initial pair in RAM
-- to detect replacements or reorderings. Do not trust nicknames as identity.
local function profiles(card)
  if type(card)~="table" or card.code~=200 or type(card.data)~="table" then return end
  local rows=card.data.profile_list
  if type(rows)~="table" or not rows[1] or not rows[2] then return end
  local ids,active={}
  for i,row in pairs(rows) do
    if (i~=1 and i~=2) or type(row)~="table" or row.class~=2
      or not util.valid_iccid(row.iccid) or (row.state~=1 and row.state~=0) then return end
    local provider=type(row.sp_name)=="string" and trim(row.sp_name):lower()
    local role=provider=="bics" and "eiot" or provider=="roamless" and "roamless" or nil
    if not role or ids[role] then return end
    ids[role]=row.iccid
    if row.state==1 then
      if active then return end
      active=role
    end
  end
  local env=card.data.env
  if not active or ids.eiot==ids.roamless or (env~=nil and
    (type(env)~="table" or env.iccid~=ids[active])) then return end
  return ids,active
end

-- Other card layouts can still report shape without revealing labels or IDs.
local function shape(card)
  local rows=type(card)=="table" and card.code==200 and type(card.data)=="table"
    and card.data.profile_list
  if type(rows)~="table" then return "unknown" end
  local n,selected=0,0
  for i,row in pairs(rows) do
    if type(i)~="number" or i<1 or i>32 or i%1~=0 or type(row)~="table" or
      (row.state~=0 and row.state~=1) then return "unknown" end
    n,selected=n+1,selected+row.state
  end
  for i=1,n do if not rows[i] then return "unknown" end end
  return n.." selected_rows="..selected
end

local function topology(r)
  local bus=trim(output(r,"bus"))
  local link=r.decode(output(r,"logical"))
  return bus:match("/1%-1%.2/1%-1%.2:%d+%.%d+$")~=nil
    and bus==trim(output(r,"control"))
    and trim(output(r,"driver")):match("/qmi_wwan$")~=nil
    and type(link)=="table" and (link.device==x.ifname or link.l3_device==x.ifname)
    and (link.device==nil or link.device==x.ifname)
    and (link.l3_device==nil or link.l3_device==x.ifname)
end

local function inventory(r,emit)
  local model=trim(r.file("model")):upper()
  local board=model:match("%f[%w]GL%-XE300%f[%W]")~=nil and not model:find("XE300%-")
  local fw=trim(r.file("firmware"))==x.firmware
  local usb=topology(r)
  local t=r.inventory()
  emit("model="..(board and "XE300" or "unconfirmed").." firmware="..
    (fw and "4.3.31" or "unconfirmed").." usb_route_match="..yes(usb))
  local flags={}
  for _,name in ipairs({"json","curl","timeout","ip","ubus","readlink","gl_modem","ping","sleep"}) do
    flags[#flags+1]=name.."="..yes(t[name])
  end
  emit(table.concat(flags," "))
  return board and fw and usb and t.json and t.timeout and t.gl_modem and t.ip,t
end

local function probe(r,k,t)
  local a=r.query(k)
  local answer
  if k=="icmp" then
    if a.rc==0 then answer="reply"
    elseif a.rc==1 and (a.out or ""):find("100%% packet loss") then answer="timeout" end
  else
    local time=tonumber(a.out)
    if time and time>0 then answer="reply"
    elseif a.rc==28 and time==0 then answer="timeout" end
  end
  return {mono=t,ifname=x.ifname,host=k=="tcp2" and "8.8.8.8" or "1.1.1.1",outcome=answer}
end

-- The shadow world assumes eligibility and completion of hypothetical
-- repairs only. It cannot dispatch, fake a card change or confirm a switch.
local function preview(o,previous)
  local function plan()
    return {apn_verified=true,credit_verified=true,usable_until=o.mono+7200}
  end
  o.wall,o.clock_ok=o.mono,true
  o.plans={eiot=plan(),roamless=plan()}
  o.capabilities={reconnect=true,modem_restart=true}
  o.exclusive,o.operator_idle,o.backup_disabled=true,true,true
  o.command_uncertain,o.cap_clear,o.return_verified,o.journal_ready=false,true,true,true
  if previous.awaiting then
    o.completed={kind=previous.awaiting,sent=previous.sent,incident=previous.incident,source=previous.source}
  end
end

local function value(v)
  if v==nil then return "unknown" end
  return yes(v)
end

function M.run(mode,r,emit)
  if mode~="inspect" and mode~="status" and mode~="watch" and mode~="watch-probes" then
    return "unsupported"
  end
  emit("XE300 bench v2 | execution=disabled | plan, cap and Network Backup unknown")
  local match,tools=inventory(r,emit)
  if mode=="inspect" then return "inventory_only" end
  if not match then return "preflight_blocked" end
  if mode=="watch-probes" and not (tools.curl and tools.ping) then return "probes_unavailable" end
  local model=r.query("modem")
  if not modem.completed(model) or not model.out:upper():match("EC25AF") then
    return "modem_unconfirmed"
  end
  local apn=r.query("contexts")
  local found=modem.completed(apn) and apn.out:match('%+CGDCONT:%s*%d+,%s*"[^"]+",%s*"[^"]+"')
  emit("modem=EC25-AF APN_context="..(found and "present" or "unknown").." negotiated_APN=unknown")
  local first,bytes,ids,state,rev,last,last_role
  local journal={compare_store=function(expected,record)
    if rev~=expected then return false end
    rev=record.revision
    return true
  end}
  if mode~="status" then
    emit("WHAT-IF ONLY: assumes eligible plans, exclusive control, backup off and completed repairs")
  end
  for i=1,46 do
    local t=now(r)
    if not t or (last and (t<=last or t-last>45)) then return "clock_or_gap" end
    if i>1 and not topology(r) then return "interface_unconfirmed" end
    first,last=first or t,t
    local card=tools.curl and r.decode(output(r,"status")) or nil
    local pair,active=profiles(card)
    local snapshot={mono=t,ifname=x.ifname,context={device=x,mono=t,card=card,
      card_verified=pair~=nil,card_mono=t},lte=r.query("lte"),
      ip4=r.query("ip4"),ip6=r.query("ip6"),rx=r.file("rx"),tx=r.file("tx")}
    if mode=="watch-probes" and pair and (not ids or (ids.eiot==pair.eiot and ids.roamless==pair.roamless and active==state.source)) then
      for _,k in ipairs({"tcp1","tcp2","icmp"}) do snapshot[k]=probe(r,k,t) end
    end
    local done=now(r)
    if not done or done<t or done-t>=30 then return "sample_timeout" end
    -- A counter delta spanning the switch belongs to neither role reliably.
    if active ~= last_role then bytes=nil end
    last_role=active
    local o
    o,bytes=replay.decode(snapshot,bytes)
    emit(string.format("+%ds profiles=%s active=%s LTE=%s IPv4_only=%s RX_growth=%s TCP=%s/%s ICMP=%s",
      t-first,shape(card),active or "unknown",o.reg or "unknown",
      value(o.ip),value(o.traffic),value(o.tcp1),value(o.tcp2),value(o.icmp)))
    if not tools.curl then return "missing_status_client" end
    if not pair then return "card_unconfirmed" end
    if mode=="status" then return "status_only" end
    if not ids then
      ids=pair
      state=session.start("shadow",active,ids,journal)
    elseif ids.eiot~=pair.eiot or ids.roamless~=pair.roamless then
      return "profile_pair_changed"
    end
    preview(o,state)
    local event,already= nil,state.adopted
    state,event=session.advance(journal,state,o)
    if state.adopted and not already then
      emit("OBSERVED adopted from="..state.adopted.from.." to="..state.adopted.to.." cause=unknown")
    end
    emit("WHAT-IF "..(event and ("would_"..(event.would_repair or "select_"..event.would_try)) or state.reason))
    if event and event.would_try then return "selection_boundary" end
    if state.review_required then return "review" end
    if i<46 and not r.sleep(30-(done-t)) then return "sleep_failed" end
  end
  return "limit"
end
return M
