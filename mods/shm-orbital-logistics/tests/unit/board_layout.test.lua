local board = require('src.gui.modal.shared.board_layout')

local function names(items)
  local list = {}
  for index, entry in ipairs(items) do
    list[index] = entry.name
  end
  return list
end

local function positions(items)
  local list = {}
  for index, entry in ipairs(items) do
    list[index] = entry.pos
  end
  return list
end

describe('filter board positions', function()
  it('fills the first free slots in array order inside one row', function()
    local layout = board.slots({ { name = 'iron-plate', min = 10 }, { name = 'copper-plate', min = 20 } })
    assert_eq({ layout.placed[1], layout.placed[2], layout.last, layout.rows }, { 1, 2, 2, 1 })
    assert_eq({ layout.position[1], layout.position[2] }, { 1, 2 })
    assert_eq(board.slots({}).rows, 1)
  end)

  it('adds a row as soon as the last slot of the previous row is taken', function()
    local full = {}
    for pos = 1, 10 do
      full[pos] = { name = 'item-' .. pos, min = 1, pos = pos }
    end
    assert_eq({ board.slots(full).last, board.slots(full).rows }, { 10, 2 })
    -- A position taken twice goes to the first free slot: the last one.
    full[10].pos = 9
    assert_eq(board.slots(full).position[10], 10)
    full[10] = nil
    assert_eq({ board.slots(full).last, board.slots(full).rows }, { 9, 1 })
    full[9].pos = 20
    assert_eq({ board.slots(full).last, board.slots(full).rows }, { 20, 3 })
  end)

  it('keeps the slot an item was dropped on, gaps and duplicates included', function()
    local layout = board.slots({ { name = 'a', min = 1, pos = 1 }, { name = 'b', min = 2, pos = 10 } })
    assert_eq({ layout.placed[1], layout.placed[10], layout.last, layout.rows }, { 1, 2, 10, 2 })
    assert_nil(layout.placed[5])
    -- A position taken twice goes to the first free slot, zero is no position.
    local clash = board.slots({ { name = 'a', pos = 3 }, { name = 'b', pos = 3 }, { name = 'c', pos = 0 } })
    assert_eq({ clash.position[1], clash.position[2], clash.position[3] }, { 3, 1, 2 })
  end)

  it('move: a free target takes the item on its slot, an occupied one swaps', function()
    local moved = board.move({ { name = 'a', min = 1 }, { name = 'b', min = 2 } }, 1, 5)
    assert_eq(names(moved), { 'b', 'a' })
    assert_eq(positions(moved), { 2, 5 })
    assert_eq({ moved[2].min }, { 1 })
    local swapped = board.move({ { name = 'a', min = 1 }, { name = 'b', min = 2 } }, 1, 2)
    assert_eq(names(swapped), { 'b', 'a' })
    assert_eq(positions(swapped), { 1, 2 })
  end)

  it('move onto the last slot of the last row adds a row below', function()
    local moved = board.move({ { name = 'a', min = 1 }, { name = 'b', min = 2 } }, 1, 10)
    assert_eq(names(moved), { 'b', 'a' })
    assert_eq({ moved[2].pos, board.slots(moved).rows }, { 10, 2 })
  end)

  it('move: no item on the source, the same slot or a bad target gives nil', function()
    local items = { { name = 'a', min = 1 }, { name = 'b', min = 2 } }
    assert_nil(board.move(items, 5, 1))
    assert_nil(board.move(items, 1, 1))
    assert_nil(board.move(items, 2, 0))
    assert_nil(board.move(items, 2, 'x'))
    assert_eq(names(items), { 'a', 'b' })
  end)

  it('add: a picked item lands on the slot it was picked from, a duplicate is refused', function()
    local added = board.add({ { name = 'a', min = 1 } }, 'b', 0, 7)
    assert_eq(names(added), { 'a', 'b' })
    assert_eq({ added[2].pos, added[2].min }, { 7, 0 })
    assert_nil(board.add({ { name = 'a', min = 1 } }, 'a', 0, 7))
    assert_eq(positions(board.add({ { name = 'a', min = 1 } }, 'c', 0, nil)), { 1, 2 })
  end)

  it('remove keeps the other items on their slots', function()
    local removed = board.remove({ { name = 'a', min = 1, pos = 1 }, { name = 'b', min = 2, pos = 10 } }, 1)
    assert_eq(names(removed), { 'b' })
    assert_eq(positions(removed), { 10 })
    assert_nil(board.remove({ { name = 'a', pos = 1 } }, 4))
  end)

  it('set_min edits the item on a position and keeps the order', function()
    local updated = board.set_min({ { name = 'a', min = 1, pos = 4 }, { name = 'b', min = 2, pos = 2 } }, 4, 500)
    assert_eq({ updated[1].name, updated[2].name, updated[2].min }, { 'b', 'a', 500 })
    assert_nil(board.set_min({ { name = 'a', pos = 1 } }, 3, 5))
  end)
end)
