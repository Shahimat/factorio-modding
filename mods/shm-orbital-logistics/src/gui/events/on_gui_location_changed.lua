local reorder = require('src.gui.modal.shared.reorder')
local guard = require('src.gui.events.guard')

local function handle(event)
  reorder.location(event)
end

return { handle = guard.wrap('on_gui_location_changed', handle) }
