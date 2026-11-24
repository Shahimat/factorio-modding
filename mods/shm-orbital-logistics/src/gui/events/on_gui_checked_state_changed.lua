-- Checkbox state changes (the v2 proxy flag) are forwarded to the engine,
-- which finds the owning component's action.
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_checked_state_changed: ' .. tostring(err))
    end
  end
end

local function handle(event)
  engine_api.dispatch('on_gui_checked_state_changed', event)
end

return { handle = guarded(handle) }
