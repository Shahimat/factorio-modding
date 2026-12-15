local pipette = require('src.gui.modal.shared.pipette')
local reorder = require('src.gui.modal.shared.reorder')
local hover = require('src.gui.modal.shared.hover')
local guard = require('src.gui.events.guard')

local function handle(event)
  reorder.cancel(event.player_index)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  local element = event.element or hover.last(event.player_index)
  local tags = hover.valid(element) and element.tags or nil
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

return { handle = guard.wrap('on_pipette', handle) }
