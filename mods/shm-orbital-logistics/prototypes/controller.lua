-- Оркестратор домена: обходит платформы порциями, собирает снимки хабов,
-- решает решателем и применяет решение ванильными средствами — своей
-- секцией мода и `active` секций груза на этом хабе. Секции игрока по
-- полям фильтров не правит. Сущности внутренней логики лежат рядом в
-- prototypes/: кеш — cache.lua, реестр платформ — platform_state.lua,
-- орбитальный след — orbit.lua, служебные секции — own_sections.lua,
-- снимки — snapshot.lua, направленные склады — depot.lua. Регистрации
-- событий и жизненный цикл — только control.lua.

local tags = require('prototypes.tags')
local resolver = require('prototypes.resolver')
local own_section = require('prototypes.own_section')
local cache = require('prototypes.cache')
local platform_state = require('prototypes.platform_state')
local orbit = require('prototypes.orbit')
local own_sections = require('prototypes.own_sections')
local snapshot = require('prototypes.snapshot')
local depot = require('prototypes.depot')
local filters = require('prototypes.filters')

local controller = {}

controller.SETTING = 'shm-orbital-logistics-enabled'

local function enabled()
  return settings.global[controller.SETTING].value == true
end

--- Порций прохода: раз в `SLICE_TICKS` обрабатывается одна, полный круг —
--- раз в секунду. Замер V-10: полный проход по 40 платформам с 4×40
--- фильтрами стоит ~4 мс, порция — шестую часть.
controller.SLICES = 6
controller.SLICE_TICKS = 10

local function platforms()
  local list = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
        list[#list + 1] = platform
      end
    end
  end
  return list
end

--- Совместимость с легаси: хабы под фильтрами v2 обслуживает сущность
--- фильтров (разделение по хабу — решение по умолчанию раунда v2);
--- prepare получает все платформы и поддерживает спящее направленное
--- состояние смешанных хабов.

--- Зачистка storage от записей удалённых платформ и хабов: орбитальный
--- след, состояние платформы и кеш фильтров по unit_number хаба. Возвращает
--- список живых платформ — полный проход всё равно начинается с него.
local function sweep()
  local list = platforms()
  local alive = {}
  local hubs = {}
  for _, platform in ipairs(list) do
    alive[platform.index] = true
    hubs[platform.hub.unit_number] = true
  end
  orbit.prune(alive)
  platform_state.prune(alive)
  cache.prune_hubs(hubs)
  return list
end

local function depot_here(snap)
  if not snap.location then
    return false
  end
  for _, tag in ipairs(snap.depots) do
    if tags.depot_active_at(tag, snap.location) then
      return true
    end
  end
  return false
end

--- Перехват хаба схемой v2 — полный переход платформы от легаси-слоёв:
--- снимается направленное состояние, включаются выключенные модом секции,
--- уходят служебная секция легаси и орбитальный след. Идемпотентно: зовётся
--- созданием первого фильтра и каждой порцией контроллера. Группы игрока со
--- старыми метками остаются на хабе обычными секциями — решение владельца
--- 2026-11-24, переноса в фильтры v2 нет.
function controller.take_over(platform)
  if not filters.managed(platform) then
    return
  end
  local hub = platform.hub
  if not (hub and hub.valid) then
    return
  end
  if storage.depot_hubs and storage.depot_hubs[hub.unit_number] then
    depot.drop_legacy_state(hub)
  end
  local state = storage.platforms and storage.platforms[platform.index]
  if state then
    state.released = state.released or {}
    platform_state.write_release(hub, state, {})
    own_sections.drop_own(hub.get_logistic_sections(), platform)
    platform_state.clear(platform.index)
  end
  orbit.drop(platform.index)
end

--- Обрабатывает переданные платформы. Соседей по орбите, не попавших в
--- список, видит по их последнему известному состоянию.
local function process(list)
  if not enabled() then
    return
  end
  cache.advance_pass()
  local orbit_state = orbit.state()

  local surveyed = {}
  local legacy = {}
  for _, platform in ipairs(list) do
    if filters.managed(platform) then
      -- Хаб под фильтрами v2: легаси-состояние снимается перехватом (один
      -- раз), легаси-решение не выполняется — только фазы.
      controller.take_over(platform)
      filters.apply(platform)
    else
      legacy[#legacy + 1] = platform
    end
  end
  for _, platform in ipairs(legacy) do
    local snap = snapshot.survey(platform)
    surveyed[#surveyed + 1] = snap
    local known = orbit_state[platform.index]
    local here = snap.location and orbit.where_of(platform, snap.location) or nil
    if known and known.where ~= here then
      known.offered = {}
    end
    orbit_state[platform.index] = orbit_state[platform.index] or { offered = {} }
    orbit_state[platform.index].where = here
    orbit_state[platform.index].depot = depot_here(snap)
  end

  local depot_orbits = {}
  for _, entry in pairs(orbit_state) do
    if entry.where and entry.depot then
      depot_orbits[entry.where] = true
    end
  end

  local snaps = {}
  for _, snap in ipairs(surveyed) do
    local here = orbit_state[snap.platform.index].where
    local at_depot = here ~= nil and depot_orbits[here] == true
    if snap.tagged or snap.known or at_depot then
      snapshot.fill(snap, at_depot)
      snap.offered = resolver.cargo_offered(snap)
      snaps[#snaps + 1] = snap
    else
      snap.offered = {}
    end
    orbit_state[snap.platform.index].offered = snap.offered
  end

  for _, snap in ipairs(snaps) do
    local here = orbit_state[snap.platform.index].where
    local cargo_here = {}
    if here then
      for index, entry in pairs(orbit_state) do
        if index ~= snap.platform.index and entry.where == here then
          for key in pairs(entry.offered) do
            cargo_here[key] = true
          end
        end
      end
    end
    local result = resolver.resolve(snap, cargo_here)
    platform_state.write_release(snap.hub, snap.state, result.release)
    own_sections.write(snap, own_section.filters(result, snap.location))
    if snap.state.own == nil and next(snap.state.released) == nil then
      platform_state.clear(snap.platform.index)
    end
  end
end

--- Полный проход по всем хабам всех сил: для тестов, `remote` и смены
--- настройки.
function controller.pass()
  local all = sweep()
  filters.migrate()
  local prepared = enabled() and depot.prepare(all, snapshot.of_hub)
  process(all)
  if prepared then depot.dispatch(prepared) end
  cache.prune_groups()
end

--- Очередная порция: платформы с индексом, дающим нужный остаток.
function controller.slice(event)
  local slice = math.floor(event.tick / controller.SLICE_TICKS) % controller.SLICES
  if slice == 0 then
    -- Граница круга: зачистка записей удалённых платформ и исчезнувших
    -- групп — окно `seen_groups` к этому моменту покрывает полный круг.
    sweep()
    cache.prune_groups()
  end
  local all = platforms()
  local list = {}
  for _, platform in ipairs(all) do
    if platform.index % controller.SLICES ~= slice then
      -- не своя порция
    elseif filters.managed(platform) then
      -- Хаб под фильтрами v2: перехват и фазы применяются порционно, как
      -- легаси-решение.
      controller.take_over(platform)
      filters.apply(platform)
    else
      list[#list + 1] = platform
    end
  end
  -- Prepare получает все платформы: карта живых хабов должна покрывать
  -- каждую порцию, иначе зачистка стирает состояние чужих порций.
  local prepared = slice == 0 and enabled() and depot.prepare(all, snapshot.of_hub)
  if #list > 0 then
    process(list)
  end
  if prepared then depot.dispatch(prepared) end
end

--- Смена состояния одной платформы — прилёт, отлёт: обработать только её.
function controller.on_platform_changed(event)
  local platform = event.platform
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    local prepared = enabled() and depot.prepare(platforms(), snapshot.of_hub)
    process({ platform })
    if prepared then depot.dispatch(prepared) end
  end
end

--- Снимает всё, что мод поставил на хабы: свои секции, выключения секций
--- груза и фильтры v2. Вызывается выключением настройки — путь перед
--- удалением мода.
function controller.release_all()
  filters.release_all()
  depot.release_all()
  for _, platform in ipairs(platforms()) do
    local state = platform_state.of(platform)
    platform_state.write_release(platform.hub, state, {})
    own_sections.remove_from_hub(platform.hub)
  end
  own_sections.delete_groups_all_forces()
  platform_state.reset()
  cache.reset()
  orbit.reset()
end

--- Миграции сохранений прежних версий: записи удалённых платформ и хабов
--- подчищаются сразу, не дожидаясь прохода; реестр платформ переводится
--- на текущий формат. Явная функция жизненного цикла домена — её вызывает
--- on_configuration_changed и тесты.
function controller.migrate()
  local by_index = {}
  local hubs = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      by_index[platform.index] = platform
      if platform.hub and platform.hub.valid then
        hubs[platform.hub.unit_number] = true
      end
    end
  end
  orbit.prune(by_index)
  platform_state.prune(by_index)
  cache.prune_hubs(hubs)
  platform_state.migrate(by_index)
  filters.migrate()
end

--- Жизненный цикл домена: смена конфигурации/версий модов.
function controller.on_configuration_changed()
  controller.migrate()
end

--- Жизненный цикл домена: инициализация хранилища на новой игре.
function controller.on_init()
  platform_state.reset()
end

--- Жизненный цикл домена: реакция на смену runtime-настройки включения.
function controller.on_setting_changed(event)
  if event.setting ~= controller.SETTING then
    return
  end
  if settings.global[controller.SETTING].value then
    controller.pass()
  else
    controller.release_all()
  end
end

return controller
