local constants = require('src.gui.modal.shared.constants')
local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  if event.gui_type ~= defines.gui_type.entity then
    return
  end
  local player = game.get_player(event.player_index)
  local key = player and constants.ROOT_KEY .. player.index
  if not (player and key and engine_api.window_location_saved(key)) then
    return
  end
  engine_api.window_set_props(key, engine_api.window_args(player).props)
  engine_api.window_location_restore(key)
end

return { handle = guard.wrap('on_gui_closed', handle) }
