-- Press-and-hold dragging of a board slot. The game gives a mod neither a
-- mouse-down nor a mouse-up event: the custom input bound to the left
-- button (INPUT_DRAG) reports the press with the element under the cursor,
-- and when the button is released the game raises a hover event for the
-- element now under it (engine-ui-simulations). So: the press on a filled
-- slot arms the drag and lifts the slot natively, the next hover event on
-- another element is the release — the same filter's slot takes the item,
-- anything else cancels. A click on the pressed slot itself is a normal
-- click (the board's pick-up), the drag is dropped before it.
--
-- The icon under the cursor: a mod GUI has no layer above its windows, the
-- only thing the game draws over them is the item in the player's hand. So
-- a drag puts one piece of the item into an empty hand, and every end of
-- the drag — the move, a cancel, a click, a release outside the modal, a
-- drag that lasts too long — clears the hand. A hand that already holds
-- something gets no icon: the drag goes on without it.

local apply = require('src.gui.modal.shared.apply')
local constants = require('src.gui.modal.shared.constants')

local drag = {}

-- Тиков после нажатия, за которые значок снимается: отпускание вне
-- модалки событий не даёт, и предмет не должен оставаться в руке.
local GHOST_TICKS = 60

-- A click counts as the end of a drag only this close to the move.
local MOVED_TICKS = 2

-- player index -> { element, visual, tooltip, platform, id, block, from, item, quality, ghost, tick }
local armed = {}

-- player index -> tick of the move made by a released drag. The game raises
-- its click for the slot under the cursor right after the release (the move
-- itself); that click would open the amount window, so the click handler
-- asks whether to swallow it (decision of the owner, 2026-11-29).
local moved = {}

local function tags_of(element)
  if not element then
    return nil
  end
  -- The hover at the release of a drag may name an element the drop has
  -- just recreated: a call on a destroyed element raises, so it is caught.
  local ok, tags = pcall(function() return element.valid and element.tags or nil end)
  return ok and tags or nil
end

--- Снять значок: убрать из руки предмет, если он там ещё наш.
local function drop_ghost(player_index)
  local current = armed[player_index]
  local player = game.get_player(player_index)
  local stack = player and player.cursor_stack or nil
  if current and current.ghost and stack and stack.valid_for_read and stack.name == current.item
    and stack.quality.name == (current.quality or 'normal') then
    stack.clear()
  end
  if current then
    current.ghost = nil
  end
end

local function cancel(player_index)
  local current = armed[player_index]
  if not current then
    return
  end
  if current.ghost then
    drop_ghost(player_index)
  end
  armed[player_index] = nil
  local visual = current.visual or current.element
  if visual and visual.valid then
    visual.toggled = false
    visual.tooltip = current.tooltip
  end
end

--- Нажатие левой кнопки (custom input): на заполненном слоте доски —
--- начать перенос. Любое другое нажатие завершает прежний. У неактивного
--- слота под курсором его невидимая накладка (прозрачная кнопка): подсветка
--- и подсказка нажатого слота ставятся на приглушённую кнопку рядом с ней.
local function overlay_button(element)
  return element.type == 'sprite-button' and string.match(element.name, '__hit_%d+$') ~= nil
end

function drag.press(player_index, element)
  cancel(player_index)
  local tags = tags_of(element)
  if not (tags and tags.board_slot and tags.board_filled and tags.assignment and tags.card) then
    return
  end
  local visual = element
  if overlay_button(element) then
    -- The press came to the overlay of a switched-off slot: the highlight
    -- and the drag tooltip go to the dimmed button next to it.
    visual = element.parent and element.parent.children[1] or element
  end
  local current = {
    element = element, visual = visual, tooltip = visual.tooltip,
    platform = tags.card, id = tags.assignment, block = tags.block, from = tags.board_row,
    item = tags.board_item, quality = tags.board_quality, tick = game.tick,
  }
  armed[player_index] = current
  visual.toggled = true
  visual.tooltip = { constants.PREFIX .. '.board-drag-tooltip' }
  -- The game draws the item in hand itself: one piece, only into an empty hand.
  local player = game.get_player(player_index)
  local stack = player and player.cursor_stack or nil
  if current.item and stack and player.is_cursor_empty()
    and stack.set_stack({ name = current.item, quality = current.quality, count = 1 }) then
    current.ghost = true
  end
end

--- Наведение после нажатия — кнопка отпущена над этим элементом: слот того
--- же блока принимает предмет, остальное отменяет перенос.
function drag.hover(player_index, element)
  local current = armed[player_index]
  if not current then
    return
  end
  if element == current.element then
    -- The cursor left the pressed slot and came back: the button is still held.
    return
  end
  local pressed = current
  cancel(player_index)
  local tags = tags_of(element)
  if tags and tags.board_slot and tags.assignment == pressed.id and tags.card == pressed.platform and tags.block == pressed.block then
    if apply.board_move(game.get_player(player_index), pressed.platform, pressed.id, pressed.block, pressed.from, tags.board_row) then
      moved[player_index] = game.tick
    end
  end
end

--- Клик сразу после переноса — не действие слота: игра поднимает его для
--- элемента под курсором в момент отпускания. true — клик глотается.
function drag.swallows_click(player_index, element)
  local tick = moved[player_index]
  moved[player_index] = nil
  if not tick or game.tick - tick > MOVED_TICKS then
    return false
  end
  local tags = tags_of(element)
  return tags ~= nil and tags.board_slot == true
end

--- Клик (нажатие и отпускание на одном элементе) завершает любой перенос:
--- по нажатому слоту — это обычный клик доски, по другому — прежний перенос
--- уже отпущен вне доски.
function drag.click(player_index)
  cancel(player_index)
end

--- Каждый тик: значок снимается, когда после нажатия прошло GHOST_TICKS.
--- Сам перенос остаётся вооружённым: позднее отпускание над слотом доски
--- всё ещё переставляет предмет.
function drag.on_tick()
  for player_index, current in pairs(armed) do
    if current.ghost and game.tick - current.tick > GHOST_TICKS then
      drop_ghost(player_index)
    end
  end
end

return drag
