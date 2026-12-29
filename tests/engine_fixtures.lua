-- Invented profile identifiers only.
local F = {}

F.A = "89000000000000000011"
F.B = "89000000000000000022"
F.C = "89000000000000000033"

F.T0 = 1800000000
F.TODAY = "2027-01-15"
F.NONE = {} -- in an override, sets the field to nil

-- A shallow merge; a NONE value removes the key.
function F.merge(base, over)
  local out = {}
  for k, v in pairs(base or {}) do
    out[k] = v
  end
  for k, v in pairs(over or {}) do
    if v == F.NONE then
      out[k] = nil
    else
      out[k] = v
    end
  end
  return out
end

return F
