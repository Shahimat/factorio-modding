-- Builds storage.model snapshots for the modal from live platforms. Game
-- state reads for the gui live here and in the runtime snapshot entity;
-- components stay clean consumers of plain snapshots. Called once per
-- second for the forces whose player has the modal open, on opening the
-- modal and on platform state changes; writes go through the engine store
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
  local snap = snapshot.of_hub(platform.hub)
  return {
    index = platform.index,
    name = platform.name,
    -- The position of the platform is carried by the route: the orbit stop
    -- or the flying leg is highlighted and named in its tooltip.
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

--- Силы соединённых игроков с открытой модалкой: снимки читает только
--- открытое окно, поэтому закрытому секундная пересборка всех платформ
--- силы не нужна (на сотнях платформ это был основной потребитель тика).
local function watched()
  local forces = {}
  for _, player in pairs(game.connected_players) do
    if engine_api.modal_open(player.index) then
      forces[player.force.name] = true
    end
  end
  return forces
end

--- Every second: refresh the forces of all connected players once each —
--- only those with an open modal.
function model.refresh_all()
  for force_name in pairs(watched()) do
    model.refresh_force(force_name)
  end
end

--- Секундный такт модели: пересобрать снапшоты сил соединённых игроков с
--- открытой модалкой. Гейт по game.tick: в Factoriopedia-симуляциях
--- on_nth_tick не тикает, а on_tick — тикает. Правки фильтра модель
--- пересобирает сразу, из обработчика (apply.refresh_force).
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
--- snapshot for this platform's force — only while a player of the force
--- has the modal open. The domain controller has already handled the same
--- event — control.lua wires both in order.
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
