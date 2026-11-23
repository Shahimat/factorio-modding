-- The hub or landing pad window closed — the modal regains its remembered
-- size and position.
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local gui_engine = require('gui-engine.init')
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
  local size = layout.window(engine_api.screen_width(player), engine_api.screen_height(player))
  engine_api.window_set_props(key, {
    platforms = gui_engine.ref({ constants.MODEL_FORCES, player.force.name, 'platforms' }),
    width = size and size.width or 1100,
    height = size and size.height or 800,
  })
  engine_api.window_location_restore(key)
end

return { handle = guarded(handle) }
