-- Оркестратор домена: обходит платформы с назначениями порциями и включает
-- их статические секции по месту (filters.apply); по смене состояния
-- платформы обрабатывает только её; диспетчер капсул получает индекс орбит.
-- Платформы без назначений мод не читает и не трогает. Сущности внутренней
-- логики лежат рядом в prototypes/: назначения — filters.lua, капсулы —
-- pods.lua, диспетчер — dispatcher.lua, очистка следов снятых схем —
-- legacy_cleanup.lua. Регистрации событий и жизненный цикл — только
-- control.lua.

local filters = require('prototypes.filters')
local pods = require('prototypes.pods')
local dispatcher = require('prototypes.dispatcher')
local legacy_cleanup = require('prototypes.legacy_cleanup')

local controller = {}

controller.SETTING = 'shm-orbital-logistics-enabled'

local function enabled()
  return settings.global[controller.SETTING].value == true
end

--- Диспетчер капсул: один проход с бюджетом капсул. Индекс орбит держится
--- по событиям — смена места платформы (controller.on_platform_changed) и
--- правка назначений (filters.changed_hook), — и сверяется раз в круг
--- (rebuild_portions), поэтому порция не читает положения всех платформ.
local function dispatch(indexed, tick)
  dispatcher.pass(indexed, tick)
end

--- Порций прохода: раз в `SLICE_TICKS` обрабатывается одна, полный круг —
--- раз в секунду.
controller.SLICES = 6
controller.SLICE_TICKS = 10

--- Замер шагов порции (только у стенда): function(вид) -> function() —
--- начало и конец замера шага; nil — шаги не измеряются.
controller.meter = nil

--- Порции управляемых платформ по остатку индекса и все живые платформы с
--- индексами: пересобираются раз в круг при зачистке (и по правке
--- назначений), чтобы порция не читала индексы всех платформ. Это
--- производный кеш живых объектов: он одинаков у всех участников
--- мультиплеера, потому что строится в одном тике из состояния игры, и в
--- storage не хранится.
local portions = nil

local function rebuild_portions(all)
  local managed = {}
  for part = 0, controller.SLICES - 1 do
    managed[part] = {}
  end
  local indexed = {}
  for _, platform in ipairs(all) do
    local index = platform.index
    indexed[#indexed + 1] = { index = index, platform = platform }
    if filters.managed(platform) then
      local list = managed[index % controller.SLICES]
      list[#list + 1] = platform
      -- Роли платформы — в индекс орбит диспетчера: событие прилёта
      -- приходит не всегда (загрузка сохранения, установка места
      -- скриптом), а порция контроллера и проход диспетчера место больше
      -- не читают.
      dispatcher.index(platform)
    end
  end
  portions = { managed = managed, indexed = indexed }
end

--- Правка назначений платформы (filters.write, filters.remove): диспетчер
--- переиндексирует её сразу, а порции круга пересобираются ближайшей
--- порцией — платформа могла стать управляемой или перестать ею быть.
filters.changed_hook = function(platform)
  dispatcher.index(platform)
  portions = nil
end

--- Есть ли платформа в кеше круга (сравнение по индексу, без чтения API).
local function has_platform(indexed, platform)
  local index = platform.index
  for _, entry in ipairs(indexed) do
    if entry.index == index then
      return true
    end
  end
  return false
end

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

--- Зачистка индекса диспетчера от записей удалённых платформ. Возвращает
--- список живых платформ — полный проход всё равно начинается с него.
local function sweep()
  local list = platforms()
  local alive = {}
  for _, platform in ipairs(list) do
    alive[platform.index] = true
  end
  dispatcher.prune(alive)
  return list
end

--- Применяет назначения платформы, если они есть и хаб жив.
local function apply(platform)
  if not filters.managed(platform) then
    return
  end
  local hub = filters.hub_of(platform)
  if hub and hub.valid then
    filters.apply(platform)
  end
end

--- Полный проход по всем платформам: для тестов, `remote` и смены
--- настройки. Миграция реестра — до пересбора порций: восстановленные
--- записи сразу попадают в управляемые.
function controller.pass()
  local all = sweep()
  filters.migrate()
  rebuild_portions(all)
  if not enabled() then
    return
  end
  for _, platform in ipairs(all) do
    apply(platform)
  end
  dispatch(portions.indexed, game.tick)
end

--- Очередная порция: платформы с индексом, дающим нужный остаток.
function controller.slice(event)
  local slice = math.floor(event.tick / controller.SLICE_TICKS) % controller.SLICES
  if slice == 0 then
    -- Граница круга: зачистка записей удалённых платформ и пересборка
    -- порций по списку зачистки.
    local meter = controller.meter and controller.meter('slice-circle')
    local all = sweep()
    rebuild_portions(all)
    if meter then meter() end
  end
  if not portions then
    rebuild_portions(platforms())
  end
  local meter = controller.meter and controller.meter('slice-managed')
  if enabled() then
    for _, platform in ipairs(portions.managed[slice]) do
      apply(platform)
    end
  end
  if meter then meter() end
  meter = controller.meter and controller.meter('slice-dispatch')
  if enabled() then dispatch(portions.indexed, event.tick) end
  if meter then meter() end
end

--- Смена состояния одной платформы — прилёт, отлёт: обработать только её.
--- Диспетчер узнаёт новое место сразу и делает проход по её орбите.
function controller.on_platform_changed(event)
  local platform = event.platform
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    filters.locate(platform)
    if not enabled() then
      return
    end
    apply(platform)
    dispatcher.index(platform)
    -- Список платформ с индексами — из кеша круга; новая платформа,
    -- которой в нём нет, перестраивает кеш.
    local indexed = portions and portions.indexed or nil
    if not indexed or not has_platform(indexed, platform) then
      rebuild_portions(platforms())
      indexed = portions.indexed
    end
    dispatcher.pass(indexed, event.tick)
  end
end

--- Снимает всё, что мод поставил на хабы: секции назначений и их группы.
--- Вызывается выключением настройки — путь перед удалением мода.
function controller.release_all()
  pods.settle_pending()
  dispatcher.reset()
  filters.release_all()
  portions = nil
end

--- Миграции сохранений: следы снятых схем (версий 0.1–1.0.0) чистятся
--- один раз, пока есть их хранилища; реестр платформ переводится на
--- текущий формат, назначения переписываются по текущей схеме — роли
--- прежних схем снимаются, статические секции включаются по месту. Явная
--- функция жизненного цикла домена — её вызывает on_configuration_changed,
--- включение настройки и тесты.
function controller.migrate()
  legacy_cleanup.run()
  filters.migrate()
  filters.rewrite_all()
  dispatcher.reset()
end

--- Жизненный цикл домена: смена конфигурации/версий модов.
function controller.on_configuration_changed()
  controller.migrate()
end

--- Жизненный цикл домена: реакция на смену runtime-настройки включения.
function controller.on_setting_changed(event)
  if event.setting ~= controller.SETTING then
    return
  end
  if settings.global[controller.SETTING].value then
    -- После включения секции назначений пишутся заново по сохранившемуся
    -- реестру.
    controller.migrate()
    controller.pass()
  else
    controller.release_all()
  end
end

return controller
