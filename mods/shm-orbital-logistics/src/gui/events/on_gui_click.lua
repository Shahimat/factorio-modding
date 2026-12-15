local engine_api = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local drag = require('src.gui.modal.shared.drag')
local reorder = require('src.gui.modal.shared.reorder')
local apply = require('src.gui.modal.shared.apply')
local pipette = require('src.gui.modal.shared.pipette')
local guard = require('src.gui.events.guard')

local function handle(event)
  if reorder.click(event) then return end
  local element = event.element
  if element and element.valid and element.name == open_button.NAME then
    local player = game.get_player(event.player_index)
    if player then
      engine_api.toggle_modal(player)
    end
    return
  end
  apply.click_outside_popup(event.player_index, element)
  if drag.swallows_click(event.player_index, element) then
    return
  end
  drag.cancel(event.player_index)
  local tags = element and element.valid and element.tags or nil
  if tags and tags.picker then
    local player = game.get_player(event.player_index)
    if player and pipette.planet(player) then
      return
    end
  end
  engine_api.dispatch('on_gui_click', event)
end

return { handle = guard.wrap('on_gui_click', handle) }
