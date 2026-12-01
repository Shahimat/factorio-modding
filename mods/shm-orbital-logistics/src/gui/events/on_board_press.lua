local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_board_press: ' .. tostring(err))
    end
  end
end

local function pastes_planet(event, element)
  local tags = element and element.valid and element.tags or nil
  if not (tags and tags.picker) then
    return false
  end
  local player = game.get_player(event.player_index)
  if not (player and pipette.planet(player)) then
    return false
  end
  engine_api.dispatch('on_gui_click', {
    element = element, button = defines.mouse_button_type.left,
    player_index = event.player_index, tick = event.tick,
  })
  return true
end

local function handle(event)
  if pastes_planet(event, event.element) then
    return
  end
  drag.press(event.player_index, event.element)
end

return { handle = guarded(handle) }
