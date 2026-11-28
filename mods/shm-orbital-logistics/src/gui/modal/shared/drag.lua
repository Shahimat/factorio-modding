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

-- player index -> { element, tooltip, platform, id, from, item, ghost, tick }
local armed = {}

local function tags_of(element)
  if not (element and element.valid) then
    return nil
  end
  return element.tags
end

--- Снять значок: убрать из руки предмет, если он там ещё наш.
local function drop_ghost(player_index)
  local current = armed[player_index]
  local player = game.get_player(player_index)
  local stack = player and player.cursor_stack or nil
  if current and current.ghost and stack and stack.valid_for_read and stack.name == current.item then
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
  local element = current.element
  if element and element.valid then
    element.toggled = false
    element.tooltip = current.tooltip
  end
end

--- Нажатие левой кнопки (custom input): на заполненном слоте доски —
--- начать перенос. Любое другое нажатие завершает прежний.
function drag.press(player_index, element)
  cancel(player_index)
  local tags = tags_of(element)
  if not (tags and tags.board_slot and tags.board_filled and tags.v2filter and tags.card) then
    return
  end
  local current = {
    element = element, tooltip = element.tooltip,
    platform = tags.card, id = tags.v2filter, block = tags.block, from = tags.board_row,
    item = tags.board_item, tick = game.tick,
  }
  armed[player_index] = current
  element.toggled = true
  element.tooltip = { constants.PREFIX .. '.board-drag-tooltip' }
  -- The game draws the item in hand itself: one piece, only into an empty hand.
  local player = game.get_player(player_index)
  local stack = player and player.cursor_stack or nil
  if current.item and stack and player.is_cursor_empty() and stack.set_stack({ name = current.item, count = 1 }) then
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
  if tags and tags.board_slot and tags.v2filter == pressed.id and tags.card == pressed.platform and tags.block == pressed.block then
    apply.board_move(game.get_player(player_index), pressed.platform, pressed.id, pressed.block, pressed.from, tags.board_row)
  end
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
