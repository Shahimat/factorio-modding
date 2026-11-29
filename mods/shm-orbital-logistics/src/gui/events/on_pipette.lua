-- The game's pipette key (Q) over the modal (custom input
-- shm-ol-pipette): over a stop of a route or a planet of a picker it puts
-- the hidden item "planet icon" of that planet into the player's hand, as
-- the game's own pipette does over a building; over a filled board slot it
-- puts one piece of that item with its quality into the hand. Anywhere else
-- it releases the planet pipette. A key input names no element under the
-- cursor: the last hovered element stands for it (shared/hover). The hand
-- itself is the pipette: the pickers read it on a click. The game gets the
-- key as before.
local pipette = require('src.gui.modal.shared.pipette')
local hover = require('src.gui.modal.shared.hover')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_pipette: ' .. tostring(err))
    end
  end
end

local function handle(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  local element = event.element or hover.last(event.player_index)
  local tags = element and element.valid and element.tags or nil
  if tags and tags.route_place then
    pipette.take_planet(event.player_index, tags.route_place)
  elseif tags and tags.picker_remove then
    pipette.take_planet(event.player_index, tags.picker_remove)
  elseif tags and tags.board_item then
    pipette.defer(event.player_index, tags.board_item, tags.board_quality)
  else
    pipette.release(player)
  end
end

return { handle = guarded(handle) }
