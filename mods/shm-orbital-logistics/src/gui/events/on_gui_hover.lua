-- The mouse is over an element that raises hover events. Only the board
-- slots raise them: after a press on a slot the hover is the release of the
-- held button, shared/drag decides between a drop and a cancel.
local drag = require('src.gui.modal.shared.drag')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_hover: ' .. tostring(err))
    end
  end
end

local function handle(event)
  drag.hover(event.player_index, event.element)
end

return { handle = guarded(handle) }
