local order = {}

function order.assignments(element)
  local prefix = assert(element.name:match('^(.*_)%d+$'), 'Expected a numbered row: ' .. element.name)
  local ids = {}
  for _, sibling in ipairs(element.parent.children) do
    local id = type(sibling.name) == 'string' and sibling.name:match('^' .. prefix .. '(%d+)$')
    if id and sibling.visible then ids[#ids + 1] = id end
  end
  return table.concat(ids, ',')
end

function order.blocks(header)
  local row = header.tags
  assert(row.reorder_kind == 'block' and not row.reorder_grip, 'Expected a group header: ' .. header.name)
  local indices = {}
  for _, body in ipairs(header.parent.parent.children) do
    if body.visible then
      for _, child in ipairs(body.children) do
        local tags = child.tags
        if child.visible and tags and tags.reorder_kind == 'block' and not tags.reorder_grip
          and tags.card == row.card and tags.assignment == row.assignment then
          indices[#indices + 1] = assert(tags.block, 'Group header has no physical index: ' .. child.name)
        end
      end
    end
  end
  return table.concat(indices, ',')
end

return order
