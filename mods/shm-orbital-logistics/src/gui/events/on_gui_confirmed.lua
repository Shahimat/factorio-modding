-- Text confirmation with Enter (the v2 filter name) is forwarded to the
-- engine, which finds the owning component's action. Renaming per keystroke
-- would rewrite map data on every letter, so the pane applies on confirm.
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_confirmed: ' .. tostring(err))
    end
  end
end

local function handle(event)
  engine_api.dispatch('on_gui_confirmed', event)
end

return { handle = guarded(handle) }
