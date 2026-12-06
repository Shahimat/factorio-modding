local stubs = require('stubs.factorio')

stubs.install()

local apply = require('src.gui.modal.shared.apply')
local drag = require('src.gui.modal.shared.drag')
local hover = require('src.gui.modal.shared.hover')
local board_move = apply.board_move

local function slot(row, name, quality)
  return {
    valid = true, name = 'quota__slot_' .. row, type = name and 'sprite-button' or 'choose-elem-button',
    tags = { card = 7, assignment = 3, block = 1, board_slot = true, board_row = row,
      board_filled = name ~= nil, board_item = name, board_quality = quality },
    toggled = false, tooltip = { 'original-tooltip' },
  }
end

local function fixture()
  drag.cancel(1)
  local stack = { valid_for_read = false }
  stack.set_stack = function(value)
    stack.name, stack.quality, stack.count = value.name, { name = value.quality or 'normal' }, value.count
    stack.valid_for_read = true
    return true
  end
  stack.clear = function() stack.valid_for_read = false end
  local player = { index = 1, cursor_stack = stack, is_cursor_empty = function() return not stack.valid_for_read end }
  game.get_player = function(index) return index == 1 and player or nil end
  game.tick = 100
  local moves = {}
  apply.board_move = function(owner, ...)
    assert_true(owner == player)
    moves[#moves + 1] = { ... }
    return true
  end
  return player, slot(2, 'iron-plate', 'rare'), slot(5), moves
end

describe('deferred board drag', function()
  it('ends the whole gesture at 60 ticks even if the next hover is a valid drop target', function()
    local player, source, target, moves = fixture()
    drag.press(1, source)
    assert_true(source.toggled)
    assert_true(player.cursor_stack.valid_for_read)
    game.tick = 159
    drag.on_tick()
    assert_true(source.toggled)
    game.tick = 160
    drag.on_tick()
    assert_false(player.cursor_stack.valid_for_read)
    assert_false(source.toggled)
    assert_eq(source.tooltip, { 'original-tooltip' })
    drag.hover(1, target)
    assert_eq(moves, {})
    assert_false(drag.swallows_click(1, target))
  end)

  it('rejects an expired hover before the tick handler even when no ghost was put in the hand', function()
    local player, source, target, moves = fixture()
    player.cursor_stack.set_stack({ name = 'copper-plate', count = 10 })
    drag.press(1, source)
    game.tick = 160
    drag.hover(1, target)
    assert_eq(moves, {})
    assert_eq(source.tooltip, { 'original-tooltip' })
    assert_eq(player.cursor_stack.count, 10)
    assert_eq(player.cursor_stack.name, 'copper-plate')
  end)

  it('passes the pair from mouse-down on an inactive slot through the overlay and suppresses only the trailing click', function()
    local player, source, target, moves = fixture()
    local overlay = slot(2, 'iron-plate', 'rare')
    overlay.name, overlay.parent = 'quota__hit_2', { children = { source } }
    drag.press(1, overlay)
    assert_true(source.toggled)
    assert_false(overlay.toggled)
    source.tags.board_quality = 'epic'
    drag.hover(1, target)
    assert_eq(moves, { { 7, 3, 1, 2, 5, 'iron-plate', 'rare' } })
    assert_false(source.toggled)
    assert_eq(source.tooltip, '')
    assert_false(player.cursor_stack.valid_for_read)
    assert_true(drag.swallows_click(1, target))
    assert_false(drag.swallows_click(1, target))
    drag.hover(1, target)
    assert_eq(#moves, 1)
  end)

  it('leaves a refreshed tooltip and an enlarged stack alone when cancelling', function()
    local player, source, target, moves = fixture()
    drag.press(1, source)
    player.cursor_stack.count = 8
    source.tooltip = { 'new-tooltip' }
    drag.cancel(1)
    assert_eq(source.tooltip, { 'new-tooltip' })
    assert_false(source.toggled)
    assert_true(player.cursor_stack.valid_for_read)
    assert_eq(player.cursor_stack.count, 8)
    drag.hover(1, target)
    assert_eq(moves, {})
  end)

  it('does not clear a replacement single item of the same quality after losing ownership of the hand', function()
    local player, source = fixture()
    drag.press(1, source)
    game.tick = 101
    player.cursor_stack.set_stack({ name = 'iron-plate', quality = 'rare', count = 1 })
    drag.cursor_changed(player)
    drag.cancel(1)
    assert_true(player.cursor_stack.valid_for_read)
  end)

  it('distinguishes a replacement blueprint by its item number even within the press tick', function()
    local player, source = fixture()
    source.tags.board_item = 'blueprint'
    player.cursor_stack.item_number = 100
    drag.press(1, source)
    player.cursor_stack.item_number = 101
    drag.cancel(1)
    assert_true(player.cursor_stack.valid_for_read)
  end)
end)

describe('the last hovered element', function()
  it('clears only that player on close and tolerates a stale element whose valid property raises', function()
    local live = { valid = true }
    local stale = setmetatable({}, { __index = function() error('unavailable element') end })
    hover.enter(1, live)
    hover.enter(2, live)
    hover.clear(1)
    assert_nil(hover.last(1))
    assert_true(hover.last(2) == live)
    hover.enter(2, stale)
    assert_nil(hover.last(2))
  end)
end)

apply.board_move = board_move
stubs.remove()
