-- A hub or landing pad window opened: shift the modal left and narrower so
-- it does not cover the vanilla window — mod screen windows draw above game
-- windows. The position is remembered in the engine; the restore lives in
-- on_gui_closed.
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local gui_engine = require('gui-engine.init')
local engine_api = require('src.gui.engine')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_opened: ' .. tostring(err))
    end
  end
end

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

return { handle = guarded(handle) }
