-- Hardware contract for offline replay. One observed installation, no auto-detection.
local M = {
  id = "xe300_ec25", bus = "1-1.2", ifname = "wwan0", logical = "modem_1_1_2",
  driver = "qmi_wwan", control = "cdc-wdm0", firmware = "4.3.31",
}

function M.matches(device)
  if type(device) ~= "table" then return false end
  for _, k in ipairs({"id", "bus", "ifname", "logical", "driver", "control", "firmware"}) do
    if device[k] ~= M[k] then return false end
  end
  return true
end

-- Retain the PCI validator for the upstream hardware. Reject any unrecognised
-- hardware value, including an empty option, before it can default to enabled.
function M.restrict(cfg, main, err)
  if main.hardware == nil then return end
  cfg.hardware = M.id
  cfg.enabled, cfg.leave_seed, cfg.save_roaming, cfg.probe = false, false, false, false
  cfg.stock_section = nil -- no evidence for the stock cap section on this build
  if main.hardware ~= M.id then err("hardware", main.hardware, "is unsupported") end
  if main.enabled ~= nil and main.enabled ~= "0" then
    err("enabled", main.enabled, "must be 0 in offline mode")
  end
  for _, k in ipairs({"ifname", "bus"}) do
    if main[k] ~= nil and main[k] ~= M[k] then err(k, main[k], "does not match XE300") end
    cfg[k] = M[k]
  end
end

return M
