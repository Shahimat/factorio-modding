local drag = require('src.gui.modal.shared.drag')
local reorder = require('src.gui.modal.shared.reorder')
local hover = require('src.gui.modal.shared.hover')
local pipette = require('src.gui.modal.shared.pipette')
local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')
local apply = require('src.gui.modal.shared.apply')

local function pastes_planet(event, element)
  local tags = hover.valid(element) and element.tags or nil
  if not (tags and tags.picker) then
    return false
  end
  local player = game.get_player(event.player_index)
  if not (player and pipette.planet(player)) then
    return false
  end
  drag.cancel(event.player_index)
  engine_api.dispatch('on_gui_click', {
    element = element, button = defines.mouse_button_type.left,
    player_index = event.player_index, tick = event.tick,
  })
  return true
end

local function handle(event)
  if event.in_gui == false then
    reorder.cancel(event.player_index)
    apply.click_outside_popup(event.player_index, nil)
    drag.cancel(event.player_index)
    return
  end
  if reorder.press(event.player_index, event.element, event.cursor_display_location) then
    drag.cancel(event.player_index)
    return
  end
  if pastes_planet(event, event.element) then
    return
  end
  drag.press(event.player_index, event.element)
end

return { handle = guard.wrap('on_board_press', handle) }
