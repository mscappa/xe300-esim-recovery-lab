-- From repository root or the single-file build. No action mode exists.
package.path="bench/?.lua;src/?.lua"
if _VERSION~="Lua 5.1" or #arg~=1 or
  not ({inspect=true,status=true,watch=true,["watch-probes"]=true})[arg[1]] then
  print("Lua 5.1 | inspect | status | watch | watch-probes | execution disabled")
  if #arg>0 then os.exit(2) end
  return
end
local ok,result=pcall(function()
  local observer=require("observer")
  local reader=require("reader").open()
  return observer.run(arg[1],reader,function(s) print(s) io.stdout:flush() end)
end)
if not ok then print("stop=local_error (details suppressed)") os.exit(1) end
print("stop="..result)
if result~="inventory_only" and result~="status_only" and result~="limit"
  and result~="selection_boundary" and result~="review" then os.exit(1) end
