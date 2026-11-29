-- The mouse is over an element that raises hover events. Only the board
-- slots, the overlays, the pickers and the stops of the route raise them:
-- after a press on a slot the hover is the release of the held button,
-- shared/drag decides between a drop and a cancel; the element is also
-- remembered as the last hovered one for the pipette key (shared/hover).
local drag = require('src.gui.modal.shared.drag')
local hover = require('src.gui.modal.shared.hover')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_hover: ' .. tostring(err))
    end
  end
end

local function handle(event)
  hover.enter(event.player_index, event.element)
  drag.hover(event.player_index, event.element)
end

return { handle = guarded(handle) }
