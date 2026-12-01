local apply = require('src.gui.modal.shared.apply')
local constants = require('src.gui.modal.shared.constants')

local drag = {}

local GHOST_TICKS = 60
local MOVED_TICKS = 2

local armed = {}
local moved = {}

local function tags_of(element)
  if not element then
    return nil
  end
  local ok, tags = pcall(function() return element.valid and element.tags or nil end)
  return ok and tags or nil
end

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
  local player = game.get_player(player_index)
  local stack = player and player.cursor_stack or nil
  if current.item and stack and player.is_cursor_empty()
    and stack.set_stack({ name = current.item, quality = current.quality, count = 1 }) then
    current.ghost = true
  end
end

function drag.hover(player_index, element)
  local current = armed[player_index]
  if not current then
    return
  end
  if element == current.element then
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

function drag.swallows_click(player_index, element)
  local tick = moved[player_index]
  moved[player_index] = nil
  if not tick or game.tick - tick > MOVED_TICKS then
    return false
  end
  local tags = tags_of(element)
  return tags ~= nil and tags.board_slot == true
end

function drag.click(player_index)
  cancel(player_index)
end

function drag.on_tick()
  for player_index, current in pairs(armed) do
    if current.ghost and game.tick - current.tick > GHOST_TICKS then
      drop_ghost(player_index)
    end
  end
end

return drag
