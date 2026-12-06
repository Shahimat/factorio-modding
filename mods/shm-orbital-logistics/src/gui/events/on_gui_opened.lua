local constants = require('src.gui.modal.shared.constants')
local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  local key = constants.ROOT_KEY .. player.index
  if not engine_api.window_open(key) then
    return
  end
  local entity = player.opened
  if player.opened_gui_type ~= defines.gui_type.entity or not (entity and entity.valid)
    or (entity.type ~= 'space-platform-hub' and entity.type ~= 'cargo-landing-pad') then
    return
  end
  if engine_api.window_location_saved(key) then
    return
  end
  engine_api.window_shift_for_hub(player)
end

return { handle = guard.wrap('on_gui_opened', handle) }
