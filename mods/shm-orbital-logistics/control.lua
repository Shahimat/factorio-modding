-- Точка входа: контроллер обходит платформы порциями — полный круг раз в
-- секунду — и сразу обрабатывает платформу, сменившую состояние: прилёт,
-- отлёт, ожидание на орбите. Модалка GUI живёт на gui-engine, управление
-- ею — через фасад src/gui/init.lua.

local controller = require('runtime.controller')
local gui_engine = require('gui-engine.init')
local gui_api = require('src.gui.init')
local open_button = require('src.gui.btn-modal-open.button')
local model = require('src.gui.model')
local lines_gui = require('src.gui.lines')
local picker = require('src.gui.places_picker')

script.on_init(function()
  storage.platforms = {}
  storage.model = { forces = {} }
  storage.gui_engine = gui_engine.create_state()
  gui_api.new(storage.gui_engine, storage.model)
  for _, player in pairs(game.players) do
    open_button.ensure(player)
  end
end)

script.on_load(function()
  -- Повторное присоединение к существующим записям движка: без записи.
  if storage.gui_engine and storage.model then
    gui_api.new(storage.gui_engine, storage.model)
  end
end)

script.on_configuration_changed(function()
  storage.platforms = storage.platforms or {}
  storage.model = storage.model or { forces = {} }
  storage.gui_engine = storage.gui_engine or gui_engine.create_state()
  gui_api.new(storage.gui_engine, storage.model)
  controller.migrate()
  for _, player in pairs(game.players) do
    open_button.ensure(player)
  end
end)

script.on_event(defines.events.on_player_created, function(event)
  local player = game.get_player(event.player_index)
  if player then
    open_button.ensure(player)
  end
end)

script.on_nth_tick(controller.SLICE_TICKS, controller.slice)

script.on_event(defines.events.on_space_platform_changed_state, function(event)
  controller.on_platform_changed(event)
  model.on_platform_changed(gui_api.store(), storage.model, event)
end)

script.on_event(defines.events.on_entity_logistic_slot_changed, controller.on_slot_changed)

-- Интерфейс: кнопка открытия, модалка на движке, legacy-окно линий.
script.on_event(defines.events.on_gui_click, function(event)
  local element = event.element
  if element and element.valid and element.name == open_button.NAME then
    local player = game.get_player(event.player_index)
    if player then
      gui_api.toggle(player)
    end
    return
  end
  if gui_api.dispatch('on_gui_click', event) then
    return
  end
  if picker.on_click(event) then
    return
  end
  lines_gui.on_click(event)
end)

script.on_event(defines.events.on_gui_selection_state_changed, function(event)
  if gui_api.dispatch('on_gui_selection_state_changed', event) then
    return
  end
  lines_gui.on_selection(event)
end)

script.on_event(defines.events.on_gui_elem_changed, function(event)
  if gui_api.dispatch('on_gui_elem_changed', event) then
    return
  end
  if picker.on_elem_changed(event) then
    return
  end
  lines_gui.on_elem_changed(event)
end)

-- Отладочная сборка: настройка «Режим отладки» есть, только если в моде
-- лежат отладочные файлы (`tests/debug.lua`), а в zip релиза их нет.
local debug_build = settings.startup['shm-orbital-logistics-debug'] ~= nil
if debug_build then
  -- Наблюдатели только считают настоящие отправления/доставки демо-сети.
  -- Они нужны и FactorioTest, где настройка демо-команды может быть выключена.
  local demo_network = require('tests.demo.network')
  script.on_event(defines.events.on_rocket_launch_ordered, demo_network.on_launch)
  script.on_event({ defines.events.on_cargo_pod_started_ascending, defines.events.on_cargo_pod_finished_ascending }, demo_network.on_departure)
  script.on_event(defines.events.on_cargo_pod_delivered_cargo, demo_network.on_delivery)
  script.on_event(defines.events.on_forces_merging, demo_network.on_forces_merging)
end
if debug_build and script.active_mods['shm-ui-test-engine'] then
  require('tests.ui.adapter').register()
end
local demo = nil
if debug_build and settings.startup['shm-orbital-logistics-debug'].value then
  demo = require('tests.demo.commands')
  demo.register()
end

-- Раз в секунду: снапшоты модели для модалки, проход движка (в том числе
-- ремонт внешне повреждённых native-элементов), кнопка открытия.
script.on_nth_tick(60, function(event)
  model.refresh_all(gui_api.store(), storage.model)
  gui_api.refresh()
  for _, player in pairs(game.connected_players) do
    open_button.ensure(player)
  end
  if demo then
    demo.on_tick(event)
  end
end)

commands.add_command('shm-orbital-lines', { 'shm-orbital-logistics.command-lines' }, function(event)
  local player = event.player_index and game.get_player(event.player_index)
  if player then
    lines_gui.open(player)
  end
end)

-- `pass` — пройти контроллером сейчас, не дожидаясь секунды: так тот, кто
-- только что поставил метки скриптом (демо-сцена, другой мод), не даёт ванили
-- отдать груз до первого прохода.
remote.add_interface('shm-orbital-logistics', {
  pass = controller.pass,
})

script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  if event.setting ~= controller.SETTING then
    return
  end
  if settings.global[controller.SETTING].value then
    controller.pass()
  else
    controller.release_all()
  end
end)

-- Стенд для тестов внутри игры — только в отладочной сборке: сценарии
-- запускает мод `factorio-test`, когда он включён. В релизе `tests/` нет, и
-- установленный у игрока `factorio-test` не заставит мод искать тесты.
if debug_build and script.active_mods['factorio-test'] then
  -- Сценарии ждут передачу по ~950 тиков, и не по разу: дефолтной минуты на
  -- тест не хватает.
  require('__factorio-test__/init')({
    'tests.ingame.core',
    'tests.ingame.perf',
    'tests.ingame.groups',
    'tests.ingame.lines',
    'tests.ingame.gui',
    'tests.ingame.network',
  }, { default_timeout = 5 * 60 * 60 })
end
