-- The custom input bound to the left mouse button fired: a press. It arrives
-- before the game's own handling of the click, so the drag singleton sees
-- the press on a board slot first. Under the planet pipette (Q put the
-- hidden item "planet icon" into the hand) a press on the "+" of a places
-- picker is the paste itself: the picker's click action runs right here and
-- recreates the "+", so the release of the button lands on no
-- choose-elem-button and the game's chooser never opens — closing it after
-- the click was a race (the stand hung on the open chooser).
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_filter_press: ' .. tostring(err))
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
