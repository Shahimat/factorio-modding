local constants = require('src.gui.modal.shared.constants')
local model_route = require('src.gui.model_route')
local detail_model = require('src.gui.modal.shared.detail_model')
local apply = require('src.gui.modal.shared.apply')
local snapshot = require('prototypes.snapshot')
local engine_api = require('src.gui.engine')

local model = {}

local function platform_snapshot(platform, history)
  local snap = snapshot.of_hub(platform.hub)
  return {
    index = platform.index,
    name = platform.name,
    route = model_route.build(platform, history, platform.index),
    detail = detail_model.build(platform, snap),
  }
end

local function live(force)
  local list = {}
  for _, platform in pairs(force.platforms) do
    if platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
      list[#list + 1] = platform
    end
  end
  table.sort(list, function(a, b) return a.index < b.index end)
  return list
end

function model.refresh_force(force_name)
  local force = game.forces[force_name]
  if not force then
    return
  end
  local root = storage.model.forces[force_name] or {}
  local history = root.departures or {}
  local platforms = {}
  for _, platform in ipairs(live(force)) do
    platforms[#platforms + 1] = platform_snapshot(platform, history)
  end
  engine_api.store():set({ constants.MODEL_FORCES, force_name, 'platforms' }, platforms)
  engine_api.store():set({ constants.MODEL_FORCES, force.name, 'departures' }, history)
end

local function watched()
  local forces = {}
  for _, player in pairs(game.connected_players) do
    if engine_api.modal_open(player.index) then
      forces[player.force.name] = true
    end
  end
  return forces
end

function model.refresh_all()
  for force_name in pairs(watched()) do
    model.refresh_force(force_name)
  end
end

function model.on_tick()
  if game.tick % 60 ~= 0 then
    return
  end
  model.refresh_all()
end

engine_api.model = model

apply.refresh_force = model.refresh_force

apply.find_element = engine_api.find_in_window

function model.on_platform_changed_state(event)
  local platform = event.platform
  if not (platform and platform.valid and platform.force) then
    return
  end
  if watched()[platform.force.name] then
    model.refresh_force(platform.force.name)
  end
end

return model
