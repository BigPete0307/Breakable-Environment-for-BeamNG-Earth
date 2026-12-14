-- Standalone Breakable Environment for BeamNG.Earth (v1.0.0)
-- Native JBeam breakable trees (with wood splinters, branches & stumps) plus destructible
-- power poles, street/traffic lights, fences, bus shelters, and fire hydrants with water geysers.
-- Automatically yields if TDU Earth Career is active so both mods never conflict.

local M = {}
local SETTINGS_PATH = 'settings/earth_breakable.json'
local env = nil
local cfg = { trees = true, props = true }
local yieldedToTdu = false
local uiAccum = 0

local function loadEnv()
  if env then return env end
  local ok, mod = pcall(require, 'earth_breakable/breakable_environment')
  if ok and type(mod) == 'table' then env = mod end
  return env
end

local function loadSettings()
  if type(jsonReadFile) ~= 'function' then return end
  local ok, data = pcall(jsonReadFile, SETTINGS_PATH)
  if ok and type(data) == 'table' then
    if type(data.trees) == 'boolean' then cfg.trees = data.trees end
    if type(data.props) == 'boolean' then cfg.props = data.props end
  end
end

local function saveSettings()
  if type(jsonWriteFile) ~= 'function' then return end
  pcall(jsonWriteFile, SETTINGS_PATH, { trees = cfg.trees, props = cfg.props }, true)
end

local function isTduActive()
  if package and package.loaded and type(package.loaded['tdu/breakable_environment']) == 'table' then
    return true
  end
  local tm = rawget(_G, 'tdu_main') or (type(extensions) == 'table' and rawget(extensions, 'tdu_main'))
  return type(tm) == 'table' and (type(tm.onUpdate) == 'function' or type(tm.activeBuildKit) == 'function')
end

local function isOnEarth()
  if package and package.loaded and type(package.loaded['beamngEarth/trees']) == 'table' then return true end
  if type(getCurrentLevelIdentifier) == 'function' then
    local ok, lvl = pcall(getCurrentLevelIdentifier)
    if ok and type(lvl) == 'string' and lvl:lower():find('earth', 1, true) then return true end
  end
  return false
end

local function buildStatePayload()
  local statusText = 'Idle'
  if yieldedToTdu then
    statusText = 'Managed by TDU Earth (standalone auto-yielded to avoid conflict).'
  elseif not isOnEarth() then
    statusText = 'Waiting for BeamNG.Earth level.'
  elseif env and type(env.status) == 'function' then
    local ok, txt = pcall(env.status)
    statusText = (ok and type(txt) == 'string') and txt or 'Ready'
  end
  return {
    version = '1.0.3',
    trees = cfg.trees,
    props = cfg.props,
    onEarth = isOnEarth(),
    yieldedToTdu = yieldedToTdu,
    status = statusText
  }
end

local function pushUI()
  if guihooks and type(guihooks.trigger) == 'function' then
    pcall(guihooks.trigger, 'EarthBreakableState', buildStatePayload())
  end
end

function M.getState()
  local st = buildStatePayload()
  pushUI()
  return st
end

function M.setTrees(on)
  cfg.trees = (on == true or on == 'true' or on == 1)
  saveSettings()
  if env and type(env.stop) == 'function' then pcall(env.stop) end
  if ui_message then
    pcall(ui_message, cfg.trees and 'Breakable trees: ON' or 'Breakable trees: OFF (standard collisions restored)', 2.5, 'earthBreakable')
  end
  pushUI()
  return cfg.trees
end

function M.setProps(on)
  cfg.props = (on == true or on == 'true' or on == 1)
  saveSettings()
  if env and type(env.stop) == 'function' then pcall(env.stop) end
  if ui_message then
    pcall(ui_message, cfg.props and 'Breakable poles, lights, fences & hydrants: ON' or 'Breakable props: OFF (standard collisions restored)', 2.5, 'earthBreakable')
  end
  pushUI()
  return cfg.props
end

function M.toggleTrees() return M.setTrees(not cfg.trees) end
function M.toggleProps() return M.setProps(not cfg.props) end

function M.status()
  local st = buildStatePayload()
  log('I', 'earth_breakable', 'v' .. st.version .. ' | trees=' .. tostring(st.trees) .. ' props=' .. tostring(st.props) .. ' | ' .. st.status)
  return st
end

M.onUpdate = function(dtReal, dtSim, dtRaw)
  if isTduActive() then
    if not yieldedToTdu then
      yieldedToTdu = true
      if env and type(env.stop) == 'function' then pcall(env.stop) end
      log('I', 'earth_breakable', 'TDU Earth detected; standalone Breakable Environment auto-yielded.')
    end
    return
  end
  yieldedToTdu = false
  local e = loadEnv()
  if not e or type(e.tick) ~= 'function' then return end
  local dt = tonumber(dtSim) or tonumber(dtReal) or 0.016
  pcall(e.tick, dt, cfg.trees, isOnEarth(), cfg.props)
  uiAccum = uiAccum + (tonumber(dtReal) or 0.016)
  if uiAccum >= 1.0 then
    uiAccum = 0
    pushUI()
  end
end

M.onPreRender = function(dt)
  if yieldedToTdu or not env or type(env.onPreRender) ~= 'function' then return end
  pcall(env.onPreRender, dt)
end

M.onVehicleResetted = function(id)
  if yieldedToTdu or not env then return end
  if env.isTrunk and env.isTrunk(id) then return end
  if env.resetMovement then pcall(env.resetMovement) end
end

M.onVehicleSwitched = function(oldId, newId)
  if yieldedToTdu or not env then return end
  if env.isTrunk and env.isTrunk(newId) then return end
  if env.resetMovement then pcall(env.resetMovement) end
end

M.onClientEndMission = function()
  if env and type(env.stop) == 'function' then pcall(env.stop) end
end

M.onExtensionUnloaded = function()
  if env and type(env.stop) == 'function' then pcall(env.stop) end
end

M.onExtensionLoaded = function()
  loadSettings()
  loadEnv()
  log('I', 'earth_breakable', 'Standalone Breakable Environment v1.0.1 ready (trees=' .. tostring(cfg.trees) .. ', props=' .. tostring(cfg.props) .. ')')
end

return M
