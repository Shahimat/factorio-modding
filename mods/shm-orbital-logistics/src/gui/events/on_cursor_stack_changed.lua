local pipette = require('src.gui.modal.shared.pipette')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_player_cursor_stack_changed: ' .. tostring(err))
    end
  end
end

local function handle(event)
  local player = game.get_player(event.player_index)
  if player and not pipette.planet(player) then
    pipette.sweep(player)
  end
end

return { handle = guarded(handle) }
