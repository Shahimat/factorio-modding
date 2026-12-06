local drag = require('src.gui.modal.shared.drag')
local hover = require('src.gui.modal.shared.hover')
local guard = require('src.gui.events.guard')

local function handle(event)
  hover.enter(event.player_index, event.element)
  drag.hover(event.player_index, event.element)
end

return { handle = guard.wrap('on_gui_hover', handle) }
