-- Click: the open button toggles the modal; every other click is forwarded
-- to the engine, which finds the owning component's action. A click ends a
-- press-and-hold drag: the pressed slot was released over itself. The click
-- the game raises for the slot under the cursor right after a drag move is
-- swallowed: the move is done, the amount window must not open.
local engine_api = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local drag = require('src.gui.modal.shared.drag')
local apply = require('src.gui.modal.shared.apply')
local pipette = require('src.gui.modal.shared.pipette')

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
  apply.click_outside_popup(event.player_index, element)
  drag.click(event.player_index)
  -- The "+" of a places picker under the planet pipette pasted at the press
  -- of the button (on_filter_press) and was recreated; a click that still
  -- arrives here would open the game's chooser for it — dropped.
  local tags = element and element.valid and element.tags or nil
  if tags and tags.picker then
    local player = game.get_player(event.player_index)
    if player and pipette.planet(player) then
      return
    end
  end
  if drag.swallows_click(event.player_index, element) then
    return
  end
  engine_api.dispatch('on_gui_click', event)
end

return { handle = guarded(handle) }
