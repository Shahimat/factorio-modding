-- The hub or landing pad window closed — the modal regains its remembered
-- size and position.
local constants = require('src.gui.modal.shared.constants')
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_closed: ' .. tostring(err))
    end
  end
end

local function handle(event)
  if event.gui_type ~= defines.gui_type.entity then
    return
  end
  local player = game.get_player(event.player_index)
  local key = player and constants.ROOT_KEY .. player.index
  if not (player and key and engine_api.window_location_saved(key)) then
    return
  end
  -- The same props as at the opening: the model reference, the sizes and the
  -- planet of the pipette.
  engine_api.window_set_props(key, engine_api.window_args(player).props)
  engine_api.window_location_restore(key)
end

return { handle = guarded(handle) }
