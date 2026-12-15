local FOCUS_TTL = 10
local filters = require('prototypes.filters')
local vanilla_groups = require('prototypes.vanilla_groups')
local item = require('prototypes.item')

local apply = {}

apply.refresh_force = nil
apply.find_element = nil
apply.mount_amount = nil
apply.mount_group = nil
apply.unmount_amount = nil
apply.popup_element = nil

local focus_queue = {}

local function platform_of(player, index)
  if not player or index == nil then
    return nil
  end
  local platform = player.force.platforms[index]
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    return platform
  end
  return nil
end

local function refresh_model(player, scope, platform_index)
  if not apply.refresh_force then return end
  if scope == 'force' then
    apply.refresh_force(player.force.name)
  elseif scope == 'platform' then
    apply.refresh_force(player.force.name, platform_index)
  end
end

local function edit(player, platform_index, operation, ...)
  local platform = platform_of(player, platform_index)
  if not platform then return false end
  local result, scope = operation(platform, ...)
  refresh_model(player, scope, platform_index)
  return result
end

function apply.assignment_add(player, platform_index)
  return edit(player, platform_index, filters.add) or nil
end

function apply.assignment_patch(player, platform_index, id, patch)
  return edit(player, platform_index, filters.patch, id, patch)
end

function apply.assignment_remove(player, platform_index, id)
  return edit(player, platform_index, filters.remove, id)
end

function apply.assignment_move(player, platform_index, source_id, target_id)
  return edit(player, platform_index, filters.assignment_move, source_id, target_id)
end

local function same_list(row, source)
  return type(row) == 'table' and row.card == source.card and row.reorder_kind == source.reorder_kind
end

local function same_guard(saved, current)
  return type(saved) == 'table' and saved.token == current.token and saved.group == current.group
end

local function blocks_match(source, order, blocks)
  if #order ~= #blocks then return false end
  local source_found = false
  for index, block in ipairs(blocks) do
    local row = order[block.editor_position or index]
    if not same_list(row, source) or row.assignment ~= source.assignment or row.block ~= index then return false end
    local guard = filters.block_guard(block, index)
    if not same_guard(row.block_guard, guard) then return false end
    if index == source.block then source_found = same_guard(source.block_guard, guard) end
  end
  return source_found
end

function apply.reorder_matches(player, source, order)
  if type(source) ~= 'table' or type(order) ~= 'table' or not player or player.valid == false then return false end
  local platform = platform_of(player, source.card)
  if not platform or platform.force ~= player.force then return false end
  local assignment, ids = filters.reorder_source(platform, source.assignment, source.reorder_kind == 'assignment')
  if not assignment then return false end
  if source.reorder_kind == 'block' then return blocks_match(source, order, filters.blocks_of(assignment)) end
  if not ids or #ids ~= #order then return false end
  for position, id in ipairs(ids) do
    local row = order[position]
    if not same_list(row, source) or row.assignment ~= id then return false end
  end
  return true
end

function apply.board_set(player, platform_index, id, index, items)
  return edit(player, platform_index, filters.board_set, id, index, items)
end

function apply.board_move(player, platform_index, ...)
  return edit(player, platform_index, filters.board_move, ...)
end

function apply.board_remove(player, platform_index, ...)
  return edit(player, platform_index, filters.board_remove, ...)
end

function apply.board_pick(player, platform_index, id, index, name, quality, pos, cursor)
  if not edit(player, platform_index, filters.board_pick, id, index, name, quality, pos) then
    return false
  end
  apply.open_amount(player, platform_index, id, index, pos, cursor, name, quality)
  return true
end

function apply.board_quality(player, platform_index, ...)
  return edit(player, platform_index, filters.board_quality, ...)
end

function apply.board_swap(player, platform_index, ...)
  return edit(player, platform_index, filters.board_swap, ...)
end

function apply.board_min(player_index, platform_index, ...)
  return edit(game.get_player(player_index), platform_index, filters.board_min, ...)
end

function apply.open_amount(player, platform_index, id, index, pos, cursor, expected_name, expected_quality, expected_block)
  local platform = platform_of(player, platform_index)
  if not platform or not apply.mount_amount then return false end
  local entry, block = filters.slot(platform, id, index, pos, expected_name, expected_quality, expected_block)
  if not entry then return false end
  local prototype = prototypes.item[entry.name]
  apply.mount_amount(player.index, {
    player = player.index, platform = platform_index, assignment = id, block = index, pos = pos,
    item = entry.name, quality = item.quality_of(entry), value = entry.min or 0, stack = prototype and prototype.stack_size or 100,
    block_guard = filters.block_guard(block, index),
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
  return true
end

function apply.confirm_amount(ctx)
  local props = ctx.props
  local value = ctx:get('value')
  local accepted
  if value == props.value then
    local platform = platform_of(game.get_player(props.player), props.platform)
    accepted = platform ~= nil and filters.slot(platform, props.assignment, props.block, props.pos,
      props.item, props.quality, props.block_guard) ~= nil
  else
    accepted = apply.board_min(props.player, props.platform, props.assignment, props.block,
      props.pos, value, props.item, props.quality, props.block_guard)
  end
  apply.close_amount(props.player)
  return accepted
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
  return edit(player, platform_index, filters.block_add, id)
end

function apply.block_remove(player, platform_index, id, index)
  return edit(player, platform_index, filters.block_remove, id, index)
end

function apply.block_move(player, platform_index, id, source_index, source_guard, target_index, target_guard)
  return edit(player, platform_index, filters.block_move, id, source_index, source_guard, target_index, target_guard)
end

function apply.block_active(player, platform_index, id, index, active)
  return edit(player, platform_index, filters.block_active, id, index, active)
end

function apply.group_set(player, platform_index, ...)
  return edit(player, platform_index, filters.group_set, ...)
end

function apply.group_delete(player, name, props)
  if not player then return false end
  local result, scope
  if props then
    local platform = platform_of(player, props.platform)
    if not platform then return false end
    result, scope = filters.group_delete(player.force, name, platform, props.assignment, props.block,
      props.block_guard or { group = props.name }, props.groups)
  else
    result, scope = filters.group_delete(player.force, name)
  end
  refresh_model(player, scope)
  return result
end

function apply.player_groups(platform)
  return vanilla_groups.player_names(platform.hub.force)
end

function apply.open_group(player, platform_index, id, index, cursor)
  local platform = platform_of(player, platform_index)
  local block = platform and filters.block(platform, id, index)
  if not (block and apply.mount_group) then
    return
  end
  apply.mount_group(player.index, {
    player = player.index, platform = platform_index, assignment = id, block = index,
    name = block.group or '',
    block_guard = filters.block_guard(block, index),
    groups = apply.player_groups(platform),
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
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
    focus_queue[player_index] = #rest > 0 and rest or nil
  end
end

return apply
