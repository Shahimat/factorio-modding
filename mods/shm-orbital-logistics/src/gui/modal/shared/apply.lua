local filters = require('prototypes.filters')
local vanilla_groups = require('prototypes.vanilla_groups')
local board_layout = require('src.gui.modal.shared.board_layout')

local FOCUS_TTL = 10
local SERVICE_MARK = '⚙ Orbital Logistics'

local apply = {}

apply.refresh_force = nil
apply.find_element = nil
apply.mount_amount = nil
apply.mount_group = nil
apply.unmount_amount = nil
apply.popup_element = nil

local focus_queue = {}

local function platform_of(player, index)
  if index == nil then
    return nil
  end
  local platform = player.force.platforms[index]
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    return platform
  end
  return nil
end

local function refresh_model(player)
  if apply.refresh_force then
    apply.refresh_force(player.force.name)
  end
end

local function write_assignment(platform, filter)
  filters.set(platform, filter)
end

local function registry_assignment(platform_index, id)
  local entry = storage.v2 and storage.v2[platform_index]
  return entry and entry.filters[id] or nil
end

local function block_of(platform_index, id, index)
  local filter = registry_assignment(platform_index, id)
  if not filter or type(index) ~= 'number' then
    return nil, nil
  end
  return filter, filters.blocks_of(filter)[index]
end

function apply.block_items(platform, block)
  if block.group then
    return vanilla_groups.read(platform.hub.force, block.group) or {}
  end
  return block.items or {}
end

function apply.assignment_add(player, platform_index)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  local entry = storage.v2 and storage.v2[platform.index]
  local n = entry and entry.next_id or 1
  write_assignment(platform, {
    name = 'Assignment ' .. n, kind = 'reserve', source = 'planet',
    blocks = { { group = nil, active = true, items = {} } },
  })
  refresh_model(player)
end

function apply.assignment_patch(player, platform_index, id, patch)
  local platform = platform_of(player, platform_index)
  local filter = platform and registry_assignment(platform.index, id)
  if not filter then
    return
  end
  write_assignment(platform, {
    id = id,
    name = patch.name ~= nil and patch.name or filter.name,
    kind = patch.kind ~= nil and patch.kind or filter.kind,
    from = patch.from ~= nil and patch.from or filter.from,
    to = patch.to ~= nil and patch.to or filter.to,
    source = patch.source ~= nil and patch.source or filter.source,
    sink = patch.sink ~= nil and patch.sink or filter.sink,
    proxy = patch.proxy ~= nil and patch.proxy or filter.proxy,
    supply = patch.supply ~= nil and patch.supply or filter.supply,
    items = patch.items ~= nil and patch.items or filter.items,
    blocks = patch.blocks ~= nil and patch.blocks or filters.copy_blocks(filter),
  })
  refresh_model(player)
end

function apply.assignment_remove(player, platform_index, id)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  filters.remove(platform, id)
  refresh_model(player)
end

function apply.name_typed(player_index, platform_index, id, text)
  apply.assignment_patch(game.get_player(player_index), platform_index, id, { name = text })
end

function apply.assignment_id(event, role)
  local tags = event.element and event.element.tags
  if tags and tags.assignment then
    return tags.assignment
  end
  if event.source then
    return tonumber(string.match(event.source, '^' .. role .. '(%d+)'))
  end
  return nil
end

function apply.event_patch(player, platform_index, event, role, changes)
  local id = apply.assignment_id(event, role)
  if id ~= nil then
    apply.assignment_patch(player, platform_index, id, changes)
  end
end

function apply.place_set(event)
  local set = {}
  for _, name in ipairs(event.payload.selected) do
    set[name] = true
  end
  return set
end

function apply.board_items(event)
  local items = {}
  for _, entry in ipairs(event.payload.items) do
    if entry.name then
      items[#items + 1] = board_layout.copy_entry(entry, entry.pos)
    end
  end
  return items
end

function apply.board_set(player, platform_index, id, index, items)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block) then
    return false
  end
  if apply.reject_foreign(player, platform, id, items) then
    return false
  end
  if block.group then
    if not vanilla_groups.write(platform.hub, block.group, items) then
      return false
    end
  else
    block.items = items
  end
  apply.assignment_patch(player, platform_index, id, {})
  return true
end

function apply.reject_foreign(player, platform, id, items)
  local foreign = filters.foreign_items(platform, id, items)
  local key, holder = next(foreign)
  if not key then
    return false
  end
  storage.v2_notices = storage.v2_notices or {}
  local force = storage.v2_notices[player.force.name] or {}
  force[platform.index] = force[platform.index] or {}
  force[platform.index][id] = { item = key, other = holder, tick = game.tick }
  storage.v2_notices[player.force.name] = force
  refresh_model(player)
  return true
end

function apply.board_move(player, platform_index, id, index, from, to)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local moved = platform and block and board_layout.move(apply.block_items(platform, block), from, to) or nil
  if not moved then
    return false
  end
  apply.board_set(player, platform_index, id, index, moved)
  return true
end

function apply.board_pick(player, platform_index, id, index, name, quality, pos, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block) then
    return
  end
  local added = board_layout.add(apply.block_items(platform, block), name, quality, 0, pos)
  if not added then
    return
  end
  apply.board_set(player, platform_index, id, index, added)
  apply.open_amount(player, platform_index, id, index, pos, cursor)
end

function apply.board_quality(player, platform_index, id, index, pos, quality)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.set_quality(apply.block_items(platform, block), pos, quality) or nil
  if not updated then
    return false
  end
  return apply.board_set(player, platform_index, id, index, updated)
end

function apply.board_swap(player, platform_index, id, index, pos, name, quality)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.replace(apply.block_items(platform, block), pos, name, quality) or nil
  if not updated then
    return false
  end
  return apply.board_set(player, platform_index, id, index, updated)
end

function apply.board_min(player_index, platform_index, id, index, pos, value)
  local player = game.get_player(player_index)
  local platform = player and platform_of(player, platform_index) or nil
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.set_min(apply.block_items(platform, block), pos, value) or nil
  if updated then
    apply.board_set(player, platform_index, id, index, updated)
  end
end

function apply.open_amount(player, platform_index, id, index, pos, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block and apply.mount_amount) then
    return
  end
  local items = apply.block_items(platform, block)
  local entry = items[board_layout.slots(items).placed[pos] or 0]
  if not entry then
    return
  end
  local prototype = prototypes.item[entry.name]
  apply.mount_amount(player.index, {
    player = player.index, platform = platform_index, assignment = id, block = index, pos = pos,
    item = entry.name, quality = entry.quality, value = entry.min or 0, stack = prototype and prototype.stack_size or 100,
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
end

function apply.close_amount(player_index)
  if apply.unmount_amount then
    apply.unmount_amount(player_index)
  end
end

function apply.click_outside_popup(player_index, element)
  if not apply.popup_element then
    return
  end
  local frame = apply.popup_element(player_index)
  if not frame then
    return
  end
  local node = element
  while node and node.valid do
    if node == frame then
      return
    end
    node = node.parent
  end
  apply.close_amount(player_index)
end

function apply.block_add(player, platform_index, id)
  local filter = registry_assignment(platform_index, id)
  if not filter then
    return
  end
  local blocks = filters.copy_blocks(filter)
  blocks[#blocks + 1] = { group = nil, active = true, items = {} }
  apply.assignment_patch(player, platform_index, id, { blocks = blocks })
end

function apply.block_remove(player, platform_index, id, index)
  local filter = registry_assignment(platform_index, id)
  if not filter or type(index) ~= 'number' then
    return
  end
  local blocks = filters.copy_blocks(filter)
  table.remove(blocks, index)
  apply.assignment_patch(player, platform_index, id, { blocks = blocks })
end

function apply.block_active(player, platform_index, id, index, active)
  local filter = registry_assignment(platform_index, id)
  local blocks = filter and filters.copy_blocks(filter) or nil
  local block = blocks and blocks[index or 0] or nil
  if not block then
    return
  end
  local platform = platform_of(player, platform_index)
  if active == true and platform and apply.reject_foreign(player, platform, id, apply.block_items(platform, block)) then
    return
  end
  block.active = active == true
  apply.assignment_patch(player, platform_index, id, { blocks = blocks })
end

local function each_linked_block(force, name, visit)
  for _, other in pairs(force.platforms) do
    local entry = other.valid and other.hub and other.hub.valid and storage.v2 and storage.v2[other.index] or nil
    if entry then
      for _, filter in pairs(entry.filters) do
        for _, candidate in ipairs(filters.blocks_of(filter)) do
          if candidate.group == name then
            visit(other, filter, candidate)
          end
        end
      end
    end
  end
end

local function link_block(player, platform_index, id, index, name, items)
  local filter = registry_assignment(platform_index, id)
  local blocks = filter and filters.copy_blocks(filter) or nil
  if not (blocks and blocks[index or 0]) then
    return false
  end
  blocks[index].group = name
  blocks[index].items = items
  apply.assignment_patch(player, platform_index, id, { blocks = blocks })
  return true
end

local function copy_items(items)
  local copy = {}
  for position, entry in ipairs(items or {}) do
    copy[position] = board_layout.copy_entry(entry, entry.pos)
  end
  return copy
end

function apply.group_set(player, platform_index, id, index, text, whole)
  local platform = platform_of(player, platform_index)
  local filter, block = block_of(platform_index, id, index)
  if not (platform and filter and block) then
    return false
  end
  local name = type(text) == 'string' and string.gsub(text, '^%s*(.-)%s*$', '%1') or ''
  if name == (block.group or '') then
    return true
  end
  local items = apply.block_items(platform, block)
  if name == '' then
    return link_block(player, platform_index, id, index, nil, copy_items(items))
  end
  if platform.hub.force.get_logistic_group(name) then
    local linked = vanilla_groups.read(platform.hub.force, name) or {}
    if apply.reject_foreign(player, platform, id, linked) then
      return false
    end
    return link_block(player, platform_index, id, index, name, nil)
  end
  if block.group and whole then
    return apply.block_rename(player, platform_index, id, index, name)
  end
  if not vanilla_groups.write(platform.hub, name, items) then
    return false
  end
  return link_block(player, platform_index, id, index, name, nil)
end

function apply.group_delete(player, name)
  local force = player.force
  local group = type(name) == 'string' and force.get_logistic_group(name) or nil
  if not group then
    return false
  end
  local items = vanilla_groups.items(group.filters)
  vanilla_groups.busy = true
  force.delete_logistic_group(name)
  vanilla_groups.busy = false
  each_linked_block(force, name, function(other, filter, candidate)
    candidate.group = nil
    candidate.items = copy_items(items)
    filters.resync(other)
  end)
  refresh_model(player)
  return true
end

function apply.player_groups(platform)
  local groups = {}
  for _, name in ipairs(vanilla_groups.names(platform.hub.force)) do
    if string.sub(name, 1, #SERVICE_MARK) ~= SERVICE_MARK then
      groups[#groups + 1] = name
    end
  end
  return groups
end

function apply.open_group(player, platform_index, id, index, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block and apply.mount_group) then
    return
  end
  apply.mount_group(player.index, {
    player = player.index, platform = platform_index, assignment = id, block = index,
    name = block.group or '',
    groups = apply.player_groups(platform),
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
end

function apply.block_rename(player, platform_index, id, index, text)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local name = type(text) == 'string' and string.gsub(text, '^%s*(.-)%s*$', '%1') or ''
  if not (platform and block and block.group) or name == '' or name == block.group then
    return false
  end
  local old = block.group
  if not vanilla_groups.rename(platform, old, name) then
    return false
  end
  local renamed = {}
  each_linked_block(platform.force, old, function(other, filter, candidate)
    candidate.group = name
    if not renamed[filter] then
      renamed[filter] = true
      filters.resync(other)
    end
  end)
  refresh_model(player)
  return true
end

function apply.focus(player_index, name)
  local queue = focus_queue[player_index] or {}
  queue[#queue + 1] = { name = name, tick = game.tick }
  focus_queue[player_index] = queue
end

function apply.on_tick()
  for player_index, queue in pairs(focus_queue) do
    local player = game.get_player(player_index)
    local rest = {}
    for _, request in ipairs(queue) do
      local element = nil
      if game.tick > request.tick and player then
        element = apply.find_element and apply.find_element(player, request.name) or nil
      end
      if element then
        pcall(function() element.focus() end)
      elseif game.tick - request.tick < FOCUS_TTL then
        rest[#rest + 1] = request
      end
    end
    focus_queue[player_index] = rest
  end
end

return apply
