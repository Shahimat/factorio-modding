local apply = require('src.gui.modal.shared.apply')
local constants = require('src.gui.modal.shared.constants')
local hover = require('src.gui.modal.shared.hover')
local item = require('prototypes.item')
local pipette = require('src.gui.modal.shared.pipette')

local DRAG_TICKS = 60
local MOVED_TICKS = 2
local DRAG_TOOLTIP = constants.PREFIX .. '.board-drag-tooltip'

local drag = {}
local armed = {}
local moved = {}

local function tags_of(element)
  return hover.valid(element) and element.tags or nil
end

local function holds_pair(player, current)
  local stack = player.cursor_stack
  local name, quality
  if stack and stack.valid_for_read then
    name, quality = stack.name, stack.quality.name
  else
    name, quality = pipette.ghost_of(player)
  end
  return name == current.item and quality == current.quality
end

local function expired(current)
  return game.tick - current.tick >= DRAG_TICKS
end

function drag.cancel(player_index)
  moved[player_index] = nil
  local current = armed[player_index]
  if not current then
    return
  end
  armed[player_index] = nil
  local player = game.get_player(player_index)
  if current.ghost and player then
    pipette.take_back(player, current.item, current.quality, current.converted or current.view ~= player.controller_type)
  end
  local visual = current.visual
  if not hover.valid(visual) then
    return
  end
  if not current.toggled and visual.toggled then
    visual.toggled = false
  end
  local tooltip = visual.tooltip
  if type(tooltip) == 'table' and tooltip[1] == DRAG_TOOLTIP and #tooltip == 1 then
    local tags = visual.tags
    local same_slot = tags and tags.card == current.platform and tags.assignment == current.id and tags.block == current.block
      and tags.board_row == current.from and tags.board_item == current.item
      and (tags.board_quality or item.NORMAL_QUALITY) == current.quality
    visual.tooltip = same_slot and current.tooltip or ''
  end
end

function drag.cursor_changed(player)
  local current = armed[player.index]
  if not current or not current.ghost then
    return
  end
  if not holds_pair(player, current) then
    current.ghost = nil
  elseif player.cursor_stack.valid_for_read or player.controller_type ~= current.view then
    current.converted = true
  end
end

local function overlay_button(element)
  return element.type == 'sprite-button' and string.match(element.name, '__hit_%d+$') ~= nil
end

function drag.press(player_index, element)
  drag.cancel(player_index)
  local tags = tags_of(element)
  if not (tags and tags.board_slot and tags.board_filled and tags.board_item and tags.assignment and tags.card) then
    return
  end
  local visual = element
  if overlay_button(element) then
    visual = element.parent and element.parent.children[1] or element
  end
  local current = {
    element = element, visual = visual, tooltip = visual.tooltip, toggled = visual.toggled,
    platform = tags.card, id = tags.assignment, block = tags.block, from = tags.board_row,
    item = tags.board_item, quality = tags.board_quality or item.NORMAL_QUALITY,
    block_guard = tags.block_guard, tick = game.tick,
  }
  armed[player_index] = current
  visual.toggled = true
  visual.tooltip = { DRAG_TOOLTIP }
  local player = game.get_player(player_index)
  if not player then
    return
  end
  current.view = player.controller_type
  if player.is_cursor_empty() then
    current.ghost = pipette.set_ghost(player, current.item, current.quality)
  end
end

function drag.hover(player_index, element)
  local current = armed[player_index]
  if not current then
    return
  end
  if expired(current) then
    drag.cancel(player_index)
    return
  end
  if element == current.element then
    return
  end
  drag.cancel(player_index)
  local tags = tags_of(element)
  if not (tags and tags.board_slot and tags.assignment == current.id and tags.card == current.platform and tags.block == current.block) then
    return
  end
  local player = game.get_player(player_index)
  if player and apply.board_move(player, current.platform, current.id, current.block,
    current.from, tags.board_row, current.item, current.quality, current.block_guard) then
    moved[player_index] = game.tick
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

function drag.on_tick()
  for player_index, current in pairs(armed) do
    if expired(current) then
      drag.cancel(player_index)
    end
  end
end

return drag
