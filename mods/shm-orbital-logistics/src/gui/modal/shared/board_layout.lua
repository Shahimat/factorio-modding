local board = require('prototypes.board')

local board_layout = {
  COLUMNS = 10,
  copy_entry = board.copy_entry,
  sorted = board.sorted,
  holds = board.holds,
  move = board.move,
  add = board.add,
  remove = board.remove,
  set_min = board.set_min,
  set_quality = board.set_quality,
  replace = board.replace,
}

local function with_rows(positions, columns)
  positions.columns = columns or board_layout.COLUMNS
  positions.rows = math.floor(positions.last / positions.columns) + 1
  return positions
end

function board_layout.slots(items, columns)
  return with_rows(board.positions(items), columns)
end

function board_layout.copy(items, columns)
  local copy, positions = board.copy(items)
  return copy, with_rows(positions, columns)
end

return board_layout
