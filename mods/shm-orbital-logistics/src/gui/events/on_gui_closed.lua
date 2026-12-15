local constants = require('src.gui.modal.shared.constants')
local engine_api = require('src.gui.engine')
local reorder = require('src.gui.modal.shared.reorder')
local filters = require('prototypes.filters')
local guard = require('src.gui.events.guard')

local function group_window(gui_type)
  return gui_type == defines.gui_type.entity
    or gui_type == defines.gui_type.controller
    or gui_type == defines.gui_type.logistic
end

local function handle(event)
  if reorder.internal_gui_event(event.player_index, event.element) then return end
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  engine_api.gui_closed(player, event.element)
  if event.gui_type == defines.gui_type.entity then
    local key = constants.ROOT_KEY .. player.index
    if engine_api.window_location_saved(key) then
      engine_api.window_set_props(key, engine_api.window_args(player).props)
      engine_api.window_location_restore(key)
    end
  end
  if player.force and group_window(event.gui_type) then
    filters.recover_force(player.force)
  end
end

return { handle = guard.wrap('on_gui_closed', handle) }
