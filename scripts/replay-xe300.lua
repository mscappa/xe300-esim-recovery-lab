-- From repository root, run with Lua 5.1. No command, network or device I/O.
package.path = "src/?.lua;tests/?.lua"
package.cpath = ""
local F = require("xe300_fixtures")
local function show(label, source, change)
  local events, state = F.run(source, 86400, change)
  local trace = {}
  for _,e in ipairs(events) do
    trace[#trace+1] = string.format("%02d:%02d would try %s", math.floor(e[1]/60), e[1]%60, e[2])
  end
  local outcome = state.confirmed_default and "EIOT selected" or state.reason
  if state.review_required then outcome = outcome .. " (stopped for review)" end
  print(string.format("%-28s %-54s %s", label, #trace==0 and "no proposal" or table.concat(trace, ", "), outcome))
end
print("Synthetic 24-hour scenarios. Elapsed minutes and seconds from first qualified failure.")
show("14 minutes down", "eiot", function(o,t) o.tcp1=t>=840 end)
show("Both down from EIOT", "eiot")
show("Both down from Roamless", "roamless")
show("Card returns to EIOT", "eiot", function(o,t)
  if t>=1800 then o.card=F.sample(t,"eiot").card end
end)
show("Return not confirmed", "eiot", function(o,t)
  if t>1890 then o.card=F.sample(t,"roamless").card end
end)
show("Roamless passes traffic", "eiot", function(o,t) o.traffic=t>=1350 end)
show("Card reports an error", "eiot", function(o,t) if t==1200 then o.card.code=503 end end)
show("EIOT plan status unknown", "eiot", function(o,t) if t>=1500 then o.plans.eiot=nil end end)
show("Unconfirmed command", "eiot", function(o,t) if t==1230 then o.command_uncertain=true end end)
