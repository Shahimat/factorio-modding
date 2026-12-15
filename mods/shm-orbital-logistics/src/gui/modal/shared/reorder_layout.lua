local reorder_layout = {}

function reorder_layout.target_index(heights, source_index, gap, delta_y)
  if not heights[source_index] then return nil end
  if delta_y == 0 then return source_index end
  local step, last = 1, #heights
  if delta_y < 0 then step, last = -1, 1 end
  local distance = math.abs(delta_y)
  local target = source_index
  for index = source_index + step, last, step do
    local height = heights[index]
    if distance <= gap + height / 2 then break end
    target = index
    distance = distance - gap - height
  end
  return target
end

return reorder_layout
