local reorder = require('src.gui.modal.shared.reorder')
local guard = require('src.gui.events.guard')

local function handle(event)
  reorder.cancel(event.player_index)
end

return { handle = guard.wrap('on_display_changed', handle) }
