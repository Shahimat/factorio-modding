-- Enter (the mod's confirm input): confirms the open amount window whatever
-- has the focus — the slider, the window or the modal. The game's own
-- confirm event only comes from a focused text field.
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_confirm: ' .. tostring(err))
    end
  end
end

local function handle(event)
  engine_api.confirm_amount(event.player_index)
end

return { handle = guarded(handle) }
