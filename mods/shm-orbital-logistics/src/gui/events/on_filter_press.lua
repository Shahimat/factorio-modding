-- The custom input bound to the left mouse button fired: a press. It arrives
-- before the game's own handling of the click, so the drag singleton sees
-- the press on a board slot first.
local drag = require('src.gui.modal.shared.drag')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_filter_press: ' .. tostring(err))
    end
  end
end

local function handle(event)
  drag.press(event.player_index, event.element)
end

return { handle = guarded(handle) }
