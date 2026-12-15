local reorder = require('src.gui.modal.shared.reorder')
local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  reorder.cancel(event.player_index)
  local player = game.players and game.players[event.player_index]
  if player and player.gui.screen.shm_ol_group then engine_api.fit_group(player) end
end

return { handle = guard.wrap('on_display_changed', handle) }
