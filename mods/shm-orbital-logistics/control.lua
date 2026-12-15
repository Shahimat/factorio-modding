local controller = require('prototypes.controller')
local filters = require('prototypes.filters')
local group_holders = require('prototypes.group_holders')
local gui = require('src.gui.engine')
local tick = require('src.gui.tick')
local open_button = require('src.gui.btn-modal-open.button')
local guard = require('src.gui.events.guard')
local on_init = require('src.gui.events.on_init')
local on_configuration_changed = require('src.gui.events.on_configuration_changed')
local on_platform_changed_state = require('src.gui.events.on_platform_changed_state')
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
local on_gui_location_changed = require('src.gui.events.on_gui_location_changed')
local on_display_changed = require('src.gui.events.on_display_changed')
local on_board_press = require('src.gui.events.on_board_press')
local on_confirm = require('src.gui.events.on_confirm')
local on_cursor_stack_changed = require('src.gui.events.on_cursor_stack_changed')
local on_pipette = require('src.gui.events.on_pipette')
local on_slot_changed = require('src.gui.events.on_slot_changed')
local on_research = require('src.gui.events.on_research')
local constants = require('src.gui.modal.shared.constants')

filters.changed_hook = controller.on_assignment_changed
filters.recovered_hook = gui.groups_recovered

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
script.on_event(defines.events.on_gui_location_changed, on_gui_location_changed.handle)
script.on_event(defines.events.on_player_display_resolution_changed, on_display_changed.handle)
script.on_event(defines.events.on_player_display_scale_changed, on_display_changed.handle)
script.on_event(defines.events.on_player_display_density_scale_changed, on_display_changed.handle)
script.on_event(constants.INPUT_DRAG, on_board_press.handle)
script.on_event(constants.INPUT_CONFIRM, on_confirm.handle)
script.on_event(constants.INPUT_PIPETTE, on_pipette.handle)
script.on_event(defines.events.on_player_cursor_stack_changed, on_cursor_stack_changed.handle)

script.on_event(defines.events.on_player_created, guard.wrap('on_player_created', open_button.on_player_created))
script.on_event(defines.events.on_player_joined_game, guard.wrap('on_player_joined_game', gui.on_player_joined_game))
script.on_event(defines.events.on_player_left_game, guard.wrap('on_player_left_game', gui.on_player_left_game))
script.on_event(defines.events.on_player_changed_force, guard.wrap('on_player_changed_force', gui.on_player_changed_force))
script.on_event(defines.events.on_player_removed, guard.wrap('on_player_removed', gui.on_player_removed))

script.on_nth_tick(controller.SLICE_TICKS, guard.wrap('slice', controller.slice, 'OL-TICK-ERROR'))

script.on_event(defines.events.on_space_platform_changed_state, on_platform_changed_state.handle)

script.on_event(defines.events.on_entity_logistic_slot_changed, on_slot_changed.handle)

script.on_event(defines.events.on_research_finished, on_research.handle)
script.on_event(defines.events.on_research_reversed, on_research.handle)
script.on_event(defines.events.on_force_reset, on_research.handle)
script.on_event(defines.events.on_forces_merged, on_research.handle)
script.on_event(defines.events.on_force_created, guard.wrap('on_force_created', group_holders.on_force_created))

script.on_event(defines.events.on_runtime_mod_setting_changed, guard.wrap('on_setting_changed', controller.on_setting_changed, 'OL-MODEL-ERROR'))

script.on_init(on_init.handle)
script.on_load(guard.wrap('on_load', gui.on_load))
script.on_configuration_changed(on_configuration_changed.handle)

script.on_event(defines.events.on_tick, tick.run)
if guard.test_adapter then
  require('tests.ui.adapter').register()
end

remote.add_interface('shm-orbital-logistics', {
  pass = guard.wrap('pass', controller.pass, 'OL-MODEL-ERROR'),
  on_sim_tick = guard.wrap('on_sim_tick', gui.on_sim_tick),
  on_sim_tick_apply = tick.sim_inputs,
  on_game_tick = tick.run,
})
