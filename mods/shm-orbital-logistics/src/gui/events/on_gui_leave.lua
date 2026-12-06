local hover = require('src.gui.modal.shared.hover')
local guard = require('src.gui.events.guard')

local function handle(event)
  hover.leave(event.player_index, event.element)
end

return { handle = guard.wrap('on_gui_leave', handle) }
