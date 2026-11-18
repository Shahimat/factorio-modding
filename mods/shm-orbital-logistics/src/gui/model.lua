-- Builds storage.model snapshots for the modal from live platforms. This is
-- the only new place that reads game state for the gui: components stay
-- clean consumers of plain snapshots. Called once per second and on
-- platform state changes; writes go through the engine store so its root
-- subscription refreshes the gui automatically.

local constants = require('src.gui.modal.shared.constants')
local model_route = require('src.gui.model_route')
local controller = require('runtime.controller')

local model = {}

local function platform_snapshot(platform, history)
  local location = platform.space_location
  local prototype = location and prototypes.space_location[location.name]
  local snap = controller.snapshot(platform.hub)
  local sections = {}
  for _, section in ipairs(snap.sections) do
    if section.group ~= '' then
      sections[#sections + 1] = { index = section.index, group = section.group }
    end
  end
  return {
    index = platform.index,
    name = platform.name,
    status = location and 'orbit' or 'flight',
    location_label = (prototype and prototype.localised_name) or (location and location.name) or nil,
    route = model_route.build(platform, history, platform.index),
    sections = sections,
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

--- Rebuild the platform snapshots of one force. `data` is storage.model;
--- departure history per platform is kept next to the snapshots.
function model.refresh_force(store, data, force)
  local root = data.forces[force.name] or {}
  local history = root.departures or {}
  local platforms = {}
  for _, platform in ipairs(live(force)) do
    platforms[#platforms + 1] = platform_snapshot(platform, history)
  end
  store:set({ constants.MODEL_FORCES, force.name, 'platforms' }, platforms)
  store:set({ constants.MODEL_FORCES, force.name, 'departures' }, history)
end

--- Every second: refresh the forces of all connected players once each.
function model.refresh_all(store, data)
  local done = {}
  for _, player in pairs(game.connected_players) do
    local force = player.force.name
    if not done[force] then
      done[force] = true
      model.refresh_force(store, data, player.force)
    end
  end
end

--- A platform changed state (arrival, departure): refresh only its force.
function model.on_platform_changed(store, data, event)
  local platform = event.platform
  if not (platform and platform.valid and platform.force) then
    return
  end
  model.refresh_force(store, data, platform.force)
end

return model
