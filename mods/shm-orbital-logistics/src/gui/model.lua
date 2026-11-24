-- Builds storage.model snapshots for the modal from live platforms. Game
-- state reads for the gui live here and in the runtime snapshot entity;
-- components stay clean consumers of plain snapshots. Called once per
-- second and on platform state changes; writes go through the engine store
-- so its root subscription refreshes the gui automatically. Domain
-- decisions on platform state changes are wired in control.lua before this
-- model refreshes.

local constants = require('src.gui.modal.shared.constants')
local model_route = require('src.gui.model_route')
local detail_model = require('src.gui.modal.shared.detail_model')
local apply = require('src.gui.modal.shared.apply')
local snapshot = require('prototypes.snapshot')
local engine_api = require('src.gui.engine')

local model = {}

local function platform_snapshot(platform, history)
  local location = platform.space_location
  local prototype = location and prototypes.space_location[location.name]
  local snap = snapshot.of_hub(platform.hub)
  return {
    index = platform.index,
    name = platform.name,
    status = location and 'orbit' or 'flight',
    location_label = (prototype and prototype.localised_name) or (location and location.name) or nil,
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

--- Rebuild the platform snapshots of one force. `force_name` — имя силы;
--- departure history per platform is kept next to the snapshots.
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

--- Every second: refresh the forces of all connected players once each.
function model.refresh_all()
  local done = {}
  for _, player in pairs(game.connected_players) do
    local force = player.force.name
    if not done[force] then
      done[force] = true
      model.refresh_force(force)
    end
  end
end

--- Секундный такт модели: пересобрать снапшоты всех сил соединённых
--- игроков. Гейт по game.tick: в Factoriopedia-симуляциях on_nth_tick
--- не тикает, а on_tick — тикает. Правки фильтра модель пересобирает
--- сразу, из обработчика (apply.refresh_force).
function model.on_tick()
  if game.tick % 60 ~= 0 then
    return
  end
  model.refresh_all()
end

--- Регистрация модели в singleton движка (engine.lua зовёт её per-tick в
--- симуляциях; engine.lua требует этот файл в конце своего файла).
engine_api.model = model

--- Правка фильтра из модалки пересобирает снимок силы в том же тике.
apply.refresh_force = model.refresh_force

--- Фокус в поле имени ищет элемент в окне игрока через движок.
apply.find_element = engine_api.find_in_window

--- A platform changed state (arrival, departure): refresh the gui model
--- snapshot for this platform's force. The domain controller has already
--- handled the same event — control.lua wires both in order.
function model.on_platform_changed_state(event)
  local platform = event.platform
  if not (platform and platform.valid and platform.force) then
    return
  end
  model.refresh_force(platform.force.name)
end

return model
