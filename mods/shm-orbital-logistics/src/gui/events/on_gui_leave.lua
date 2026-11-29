-- The mouse left an element that raises hover events (the board slots, the
-- overlays of switched-off slots, the pickers, the stops of the route): the
-- last hovered element of the player is forgotten — the pipette key reads
-- the element under the cursor from it (shared/hover).
local hover = require('src.gui.modal.shared.hover')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_leave: ' .. tostring(err))
    end
  end
end

local function handle(event)
  hover.leave(event.player_index, event.element)
end

return { handle = guarded(handle) }
