-- Lightweight standalone telemetry helpers for Breakable Environment
local M = {}

function M.finite(n)
  return type(n) == 'number' and n == n and n > -math.huge and n < math.huge
end

function M.shallow(x)
  if type(x) ~= 'table' then return x end
  local y = {}
  for k, v in pairs(x) do y[k] = v end
  return y
end

function M.pos(v)
  if v == nil then return nil end
  local ok, x, y, z = pcall(function() return v.x, v.y, v.z end)
  if ok and M.finite(x) and M.finite(y) and M.finite(z) then
    return { x = x, y = y, z = z }
  end
  if type(v) == 'table' and M.finite(v[1]) and M.finite(v[2]) and M.finite(v[3]) then
    return { x = v[1], y = v[2], z = v[3] }
  end
  return nil
end

function M.player()
  local ok, veh = pcall(function() return be and be:getPlayerVehicle(0) end)
  if not ok or not veh then return nil end
  local good, p, v, id, model = pcall(function()
    return M.pos(veh:getPosition()), M.pos(veh:getVelocity()), veh:getID(),
      type(veh.getJBeamFilename) == 'function' and veh:getJBeamFilename() or nil
  end)
  if not good or not p or not v then return nil end
  return {
    object = veh, pos = p, velocity = v, id = id, model = model,
    speed = math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
  }
end

return M
