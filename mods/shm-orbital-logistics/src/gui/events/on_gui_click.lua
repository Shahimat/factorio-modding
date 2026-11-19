-- Click: the open button toggles the modal; every other click is forwarded
-- to the engine, which finds the owning component's action.
local engine_api = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_gui_click: ' .. tostring(err))
    end
  end
end

local function handle(event)
  local element = event.element
  if element and element.valid and element.name == open_button.NAME then
    local player = game.get_player(event.player_index)
    if player then
      engine_api.toggle_modal(player)
    end
    return
  end
  engine_api.dispatch('on_gui_click', event)
end

return { handle = guarded(handle) }
