local engine_api = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local drag = require('src.gui.modal.shared.drag')
local apply = require('src.gui.modal.shared.apply')
local pipette = require('src.gui.modal.shared.pipette')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_click: ' .. tostring(err))
    end
  end
end

local function handle(event)
  local element = event.element
  if element and element.valid and element.name == open_button.NAME then
    local player = game.get_player(event.player_index)
    if player then
      engine_api.toggle_modal(player)
    end
    return
  end
  apply.click_outside_popup(event.player_index, element)
  drag.click(event.player_index)
  local tags = element and element.valid and element.tags or nil
  if tags and tags.picker then
    local player = game.get_player(event.player_index)
    if player and pipette.planet(player) then
      return
    end
  end
  if drag.swallows_click(event.player_index, element) then
    return
  end
  engine_api.dispatch('on_gui_click', event)
end

return { handle = guarded(handle) }
