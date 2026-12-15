local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  engine_api.window_shift_for_hub(player)
end

return { handle = guard.wrap('on_gui_opened', handle) }
