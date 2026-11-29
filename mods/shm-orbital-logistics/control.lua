-- Декларативная точка входа мода: только регистрации событий, интерфейсов
-- и команд. Сущности внутренней логики — prototypes/ (чистые правила и
-- игровые сущности крупными блоками), отображение — src/gui/ (модалка на
-- gui-engine, обработчики в src/gui/events). Рантайм инициализируется и
-- подключается к событиям здесь и только здесь.

local controller = require('prototypes.controller')
local gui = require('src.gui.engine')
local model = require('src.gui.model')
local tick = require('src.gui.tick')
local open_button = require('src.gui.btn-modal-open.button')
local on_gui_click = require('src.gui.events.on_gui_click')
local on_gui_selection_changed = require('src.gui.events.on_gui_selection_changed')
local on_gui_elem_changed = require('src.gui.events.on_gui_elem_changed')
local on_gui_text_changed = require('src.gui.events.on_gui_text_changed')
local on_gui_checked_state_changed = require('src.gui.events.on_gui_checked_state_changed')
local on_gui_confirmed = require('src.gui.events.on_gui_confirmed')
local on_gui_value_changed = require('src.gui.events.on_gui_value_changed')
local on_gui_opened = require('src.gui.events.on_gui_opened')
local on_gui_closed = require('src.gui.events.on_gui_closed')
local on_gui_hover = require('src.gui.events.on_gui_hover')
local on_gui_leave = require('src.gui.events.on_gui_leave')
local on_filter_press = require('src.gui.events.on_filter_press')
local on_confirm = require('src.gui.events.on_confirm')
local on_cursor_stack_changed = require('src.gui.events.on_cursor_stack_changed')
local on_pipette = require('src.gui.events.on_pipette')
local on_slot_changed = require('src.gui.events.on_slot_changed')
local on_research = require('src.gui.events.on_research')
local apply = require('src.gui.modal.shared.apply')
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local constants = require('src.gui.modal.shared.constants')

local debug_build = settings.startup['shm-orbital-logistics-debug'] ~= nil

-- Модалка: клик кнопки открытия, click/selection/elem внутри окна,
-- открытие и закрытие окон хабов (сдвиг модалки). Нажатие левой кнопки —
-- custom input (начало переноса слота доски), наведение — отпускание.
-- Enter — custom input: подтверждает открытое окно количества.
script.on_event(defines.events.on_gui_click, on_gui_click.handle)
script.on_event(defines.events.on_gui_selection_state_changed, on_gui_selection_changed.handle)
script.on_event(defines.events.on_gui_elem_changed, on_gui_elem_changed.handle)
script.on_event(defines.events.on_gui_text_changed, on_gui_text_changed.handle)
script.on_event(defines.events.on_gui_checked_state_changed, on_gui_checked_state_changed.handle)
script.on_event(defines.events.on_gui_confirmed, on_gui_confirmed.handle)
-- Нативный slider: значение меняется ползунком, поле и ползунок связаны.
script.on_event(defines.events.on_gui_value_changed, on_gui_value_changed.handle)
script.on_event(defines.events.on_gui_opened, on_gui_opened.handle)
script.on_event(defines.events.on_gui_closed, on_gui_closed.handle)
script.on_event(defines.events.on_gui_hover, on_gui_hover.handle)
script.on_event(defines.events.on_gui_leave, on_gui_leave.handle)
script.on_event(constants.INPUT_DRAG, on_filter_press.handle)
script.on_event(constants.INPUT_CONFIRM, on_confirm.handle)
script.on_event(constants.INPUT_PIPETTE, on_pipette.handle)
script.on_event(defines.events.on_player_cursor_stack_changed, on_cursor_stack_changed.handle)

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

-- Домен: смена фильтра секции сбрасывает кеш этой секции или её группы;
-- правка слота ванильной группы, на которую ссылается фильтр v2,
-- пересобирает фильтр.
script.on_event(defines.events.on_entity_logistic_slot_changed, on_slot_changed.handle)

-- Изменился набор доступных предметов силы — исследование завершено или
-- отменено, сила сброшена или слита: сброс кеша выбора и пересборка модели,
-- чтобы открытые пикеры взяли новый список.
script.on_event(defines.events.on_research_finished, on_research.handle)
script.on_event(defines.events.on_research_reversed, on_research.handle)
script.on_event(defines.events.on_force_reset, on_research.handle)
script.on_event(defines.events.on_forces_merging, on_research.handle)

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

-- Раз в тик — снапшоты модели, проход движка (ремонт повреждённых деревьев,
-- положение всплывающих окон), кнопка открытия и фокус в поле имени,
-- появившееся после клика по карандашу; гейты % 60 — внутри шагов.
-- Подписка одна: игра держит один обработчик на событие на мод, вторая
-- подписка на on_tick заменяет первую молча (факт движка —
-- engine-ui-simulations), поэтому шаги идут через диспетчер
-- src/gui/tick.lua. В Factoriopedia-симуляциях модовый on_tick не тикает —
-- драйвер ui-test-engine раздаёт пер-тиковые хуки через remote.
tick.add('model', model.on_tick, function(err)
  game.write_file('ol-err-model.txt', 'tick ' .. game.tick .. ': ' .. tostring(err))
  log('OL-MODEL-ERROR on_tick: ' .. tostring(err))
end)
tick.add('gui', gui.on_tick, function(err)
  log('OL-GUI-ERROR on_tick: ' .. tostring(err))
end)
tick.add('open-button', open_button.ensure_all)
tick.add('focus', apply.on_tick)
-- Значок переноса: снимается с курсора, если перенос не закончился событием.
tick.add('drag', drag.on_tick, function(err)
  log('OL-GUI-ERROR on_tick drag: ' .. tostring(err))
end)
-- Пипетка: отложенный предмет (планета или пара слота) ложится в пустую руку.
tick.add('pipette', pipette.on_tick, function(err)
  log('OL-GUI-ERROR on_tick pipette: ' .. tostring(err))
end)
script.on_event(defines.events.on_tick, tick.run)
if debug_build and script.active_mods['shm-ui-test-engine'] then
  require('tests.ui.adapter').register()
end

-- [FROZEN 2026-11-19] The /shm-orbital-lines command and the supply-lines
-- window are removed with the feature freeze; see src/gui/legacy/lines.lua.

-- `pass` — пройти контроллером сейчас, не дожидаясь секунды: так тот, кто
-- только что поставил метки скриптом (стенд, другой мод), не даёт ванили
-- отдать груз до первого прохода.
remote.add_interface('shm-orbital-logistics', {
  pass = controller.pass,
  on_sim_tick = gui.on_sim_tick,
  on_sim_tick_apply = apply.on_tick,
  -- Тот же диспетчер, что подписан на on_tick: стенд зовёт его, чтобы
  -- проверить проводку тика (в simulation модовый on_tick не тикает).
  on_game_tick = tick.run,
})

-- Стенд для тестов внутри игры — только в отладочной сборке: сценарии
-- запускает мод `factorio-test`, когда он включён. В релизе `tests/` нет, и
-- установленный у игрока `factorio-test` не заставит мод искать тесты.
if debug_build and script.active_mods['factorio-test'] then
  require('tests.ingame.suite')()
end
