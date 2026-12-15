local engine_api = require('src.gui.engine')
local reorder = require('src.gui.modal.shared.reorder')
local guard = require('src.gui.events.guard')

local function handle(event)
  if reorder.internal_gui_event(event.player_index, event.element) then return end
  reorder.cancel(event.player_index)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  engine_api.window_shift_for_hub(player)
end

return { handle = guard.wrap('on_gui_opened', handle) }
