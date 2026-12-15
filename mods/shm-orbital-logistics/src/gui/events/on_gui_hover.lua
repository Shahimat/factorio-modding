local drag = require('src.gui.modal.shared.drag')
local reorder = require('src.gui.modal.shared.reorder')
local hover = require('src.gui.modal.shared.hover')
local guard = require('src.gui.events.guard')

local function handle(event)
  if reorder.hover(event) then return end
  hover.enter(event.player_index, event.element)
  drag.hover(event.player_index, event.element)
end

return { handle = guard.wrap('on_gui_hover', handle) }
