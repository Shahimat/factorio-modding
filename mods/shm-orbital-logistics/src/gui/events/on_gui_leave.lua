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
