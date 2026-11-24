-- Декларативная точка входа мода: только регистрации событий, интерфейсов
-- и команд. Сущности внутренней логики — prototypes/ (чистые правила и
-- игровые сущности крупными блоками), отображение — src/gui/ (модалка на
-- gui-engine, обработчики в src/gui/events). Рантайм инициализируется и
-- подключается к событиям здесь и только здесь.

local controller = require('prototypes.controller')
local cache = require('prototypes.cache')
local gui = require('src.gui.engine')
local model = require('src.gui.model')
local open_button = require('src.gui.btn-modal-open.button')
local on_gui_click = require('src.gui.events.on_gui_click')
local on_gui_selection_changed = require('src.gui.events.on_gui_selection_changed')
local on_gui_elem_changed = require('src.gui.events.on_gui_elem_changed')
local on_gui_text_changed = require('src.gui.events.on_gui_text_changed')
local on_gui_checked_state_changed = require('src.gui.events.on_gui_checked_state_changed')
local on_gui_confirmed = require('src.gui.events.on_gui_confirmed')
local on_gui_opened = require('src.gui.events.on_gui_opened')
local on_gui_closed = require('src.gui.events.on_gui_closed')
local apply = require('src.gui.modal.shared.apply')
local debug_events = require('tests.demo.debug_events')

local debug_build = settings.startup['shm-orbital-logistics-debug'] ~= nil
local demo = nil

-- Модалка: клик кнопки открытия, click/selection/elem внутри окна,
-- открытие и закрытие окон хабов (сдвиг модалки).
script.on_event(defines.events.on_gui_click, on_gui_click.handle)
script.on_event(defines.events.on_gui_selection_state_changed, on_gui_selection_changed.handle)
script.on_event(defines.events.on_gui_elem_changed, on_gui_elem_changed.handle)
script.on_event(defines.events.on_gui_text_changed, on_gui_text_changed.handle)
script.on_event(defines.events.on_gui_checked_state_changed, on_gui_checked_state_changed.handle)
script.on_event(defines.events.on_gui_confirmed, on_gui_confirmed.handle)
script.on_event(defines.events.on_gui_opened, on_gui_opened.handle)
script.on_event(defines.events.on_gui_closed, on_gui_closed.handle)

-- Кнопка открытия в общей рамке mod-gui.
script.on_event(defines.events.on_player_created, open_button.on_player_created)

-- Домен: контроллер обходит платформы порциями — полный круг раз в секунду.
script.on_nth_tick(controller.SLICE_TICKS, controller.slice)

-- Домен: прилёт/отлёт платформы — сначала решения контроллера этой
-- платформы, затем снапшот gui-модели её силы.
script.on_event(defines.events.on_space_platform_changed_state, function(event)
  local ok, err = xpcall(function()
    controller.on_platform_changed(event)
    model.on_platform_changed_state(event)
  end, function(message)
    return message .. '\n' .. debug.traceback(message, 2)
  end)
  if not ok then
    log('OL-MODEL-ERROR on_space_platform_changed_state: ' .. tostring(err))
  end
end)

-- Домен: смена фильтра секции сбрасывает кеш этой секции или её группы.
script.on_event(defines.events.on_entity_logistic_slot_changed, cache.on_slot_changed)

-- Настройка включения мода.
script.on_event(defines.events.on_runtime_mod_setting_changed, controller.on_setting_changed)

script.on_init(function()
  controller.on_init()
  gui.on_init()
  open_button.ensure_all()
  -- Factoriopedia-симуляции не тикают модовые on_tick/on_nth_tick — драйвер
  -- ui-test-engine раздаёт per-tick хук зарегистрированным модам.
  local ok, err = pcall(remote.call, 'shm-ui-test-engine', 'register_sim_tick', 'shm-orbital-logistics', 'on_sim_tick')
  log('SIM-REGISTER ok=' .. tostring(ok) .. ' err=' .. tostring(err))
  pcall(remote.call, 'shm-ui-test-engine', 'register_sim_tick', 'shm-orbital-logistics', 'on_sim_tick_apply')
end)

script.on_load(function()
  gui.on_load()
end)

script.on_configuration_changed(function()
  controller.on_configuration_changed()
  gui.on_configuration_changed()
  open_button.ensure_all()
end)

-- Раз в тик с гейтом % 60: снапшоты модели, проход движка (ремонт
-- повреждённых деревьев), кнопка открытия. В Factoriopedia-симуляциях
-- on_nth_tick не тикает, а on_tick — тикает. Демо — только в отладочной
-- сборке.
script.on_event(defines.events.on_tick, function()
  local ok, err = xpcall(model.on_tick, function(message)
    return message .. '\n' .. debug.traceback(message, 2)
  end)
  if not ok then
    game.write_file('ol-err-model.txt', 'tick ' .. game.tick .. ': ' .. tostring(err))
    log('OL-MODEL-ERROR on_tick: ' .. tostring(err))
  end
end)
script.on_event(defines.events.on_tick, function()
  local ok, err = pcall(gui.on_tick)
  if not ok then
    log('OL-GUI-ERROR on_tick: ' .. tostring(err))
  end
end)
script.on_event(defines.events.on_tick, open_button.ensure_all)
-- Фокус в поле имени, появившееся после клика по карандашу, — на следующем тике.
script.on_event(defines.events.on_tick, apply.on_tick)
if debug_build then
  -- Наблюдатели считают настоящие отправления/доставки демо-сети.
  debug_events.register_debug_events()
end
if debug_build and script.active_mods['shm-ui-test-engine'] then
  require('tests.ui.adapter').register()
end

-- [FROZEN 2026-11-19] The /shm-orbital-lines command and the supply-lines
-- window are removed with the feature freeze; see src/gui/legacy/lines.lua.

-- `pass` — пройти контроллером сейчас, не дожидаясь секунды: так тот, кто
-- только что поставил метки скриптом (демо-сцена, другой мод), не даёт ванили
-- отдать груз до первого прохода.
remote.add_interface('shm-orbital-logistics', {
  pass = controller.pass,
  on_sim_tick = gui.on_sim_tick,
  on_sim_tick_apply = apply.on_tick,
})

-- Настройка «Режим отладки» и демо-команда — только в отладочной сборке.
if debug_build and settings.startup['shm-orbital-logistics-debug'].value then
  demo = require('tests.demo.commands')
  demo.register()
  script.on_event(defines.events.on_tick, demo.on_tick)
end

-- Стенд для тестов внутри игры — только в отладочной сборке: сценарии
-- запускает мод `factorio-test`, когда он включён. В релизе `tests/` нет, и
-- установленный у игрока `factorio-test` не заставит мод искать тесты.
if debug_build and script.active_mods['factorio-test'] then
  require('tests.ingame.suite')()
end
