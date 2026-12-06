local pipette = require('src.gui.modal.shared.pipette')
local drag = require('src.gui.modal.shared.drag')
local guard = require('src.gui.events.guard')

local function handle(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  drag.cursor_changed(player)
  if not pipette.planet(player) then
    pipette.sweep(player)
  end
end

return { handle = guard.wrap('on_player_cursor_stack_changed', handle) }
