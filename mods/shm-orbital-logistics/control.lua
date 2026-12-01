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
local on_board_press = require('src.gui.events.on_board_press')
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

script.on_event(defines.events.on_gui_click, on_gui_click.handle)
script.on_event(defines.events.on_gui_selection_state_changed, on_gui_selection_changed.handle)
script.on_event(defines.events.on_gui_elem_changed, on_gui_elem_changed.handle)
script.on_event(defines.events.on_gui_text_changed, on_gui_text_changed.handle)
script.on_event(defines.events.on_gui_checked_state_changed, on_gui_checked_state_changed.handle)
script.on_event(defines.events.on_gui_confirmed, on_gui_confirmed.handle)
script.on_event(defines.events.on_gui_value_changed, on_gui_value_changed.handle)
script.on_event(defines.events.on_gui_opened, on_gui_opened.handle)
script.on_event(defines.events.on_gui_closed, on_gui_closed.handle)
script.on_event(defines.events.on_gui_hover, on_gui_hover.handle)
script.on_event(defines.events.on_gui_leave, on_gui_leave.handle)
script.on_event(constants.INPUT_DRAG, on_board_press.handle)
script.on_event(constants.INPUT_CONFIRM, on_confirm.handle)
script.on_event(constants.INPUT_PIPETTE, on_pipette.handle)
script.on_event(defines.events.on_player_cursor_stack_changed, on_cursor_stack_changed.handle)

script.on_event(defines.events.on_player_created, open_button.on_player_created)

script.on_nth_tick(controller.SLICE_TICKS, controller.slice)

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

script.on_event(defines.events.on_entity_logistic_slot_changed, on_slot_changed.handle)

script.on_event(defines.events.on_research_finished, on_research.handle)
script.on_event(defines.events.on_research_reversed, on_research.handle)
script.on_event(defines.events.on_force_reset, on_research.handle)
script.on_event(defines.events.on_forces_merging, on_research.handle)

script.on_event(defines.events.on_runtime_mod_setting_changed, controller.on_setting_changed)

script.on_init(function()
  gui.on_init()
  open_button.ensure_all()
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

tick.add('model', model.on_tick, function(err)
  game.write_file('ol-err-model.txt', 'tick ' .. game.tick .. ': ' .. tostring(err))
  log('OL-MODEL-ERROR on_tick: ' .. tostring(err))
end)
tick.add('gui', gui.on_tick, function(err)
  log('OL-GUI-ERROR on_tick: ' .. tostring(err))
end)
tick.add('open-button', open_button.ensure_all)
tick.add('focus', apply.on_tick)
tick.add('drag', drag.on_tick, function(err)
  log('OL-GUI-ERROR on_tick drag: ' .. tostring(err))
end)
tick.add('pipette', pipette.on_tick, function(err)
  log('OL-GUI-ERROR on_tick pipette: ' .. tostring(err))
end)
script.on_event(defines.events.on_tick, tick.run)
if debug_build and script.active_mods['shm-ui-test-engine'] then
  require('tests.ui.adapter').register()
end

remote.add_interface('shm-orbital-logistics', {
  pass = controller.pass,
  on_sim_tick = gui.on_sim_tick,
  on_sim_tick_apply = apply.on_tick,
  on_game_tick = tick.run,
})
