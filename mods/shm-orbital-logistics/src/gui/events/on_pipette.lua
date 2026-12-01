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
