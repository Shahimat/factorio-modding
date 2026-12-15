local ADAPTER = 'shm-orbital-ui-tests'
local LONG_NAME = 'B: interplanetary deliveries of construction materials and spare platform parts'
local LONG_GROUP = 'Construction supplies for the outer planets: uncommon steel and replacement hull plates'
local NATURAL = '1,2,3'
local MOVED = '2,3,1'
local SELECTED = 2
local TRASH_CASE = 3
local sibling_order = require('__shm-orbital-logistics__/tests/e2e/support/sibling_order')
local reorder = {}

local function seed(player, platform)
  local sections = platform.hub.get_logistic_sections()
  local member = assert(sections.add_section(LONG_GROUP), 'Could not create the long-named group')
  member.set_slot(3, {value = {type = 'item', name = 'steel-plate', quality = 'uncommon', comparator = '='}, min = 71})
  assert(sections.remove_section(member.index))
  local group = assert(platform.force.get_logistic_group(LONG_GROUP), 'The group did not outlive its temporary section')
  assert(group.filters[3] and group.filters[3].min == 71, 'The fixture group is missing its third slot')
  for id, name in ipairs({ 'A: fuel', LONG_NAME, 'C: science' }) do
    assert(remote.call(ADAPTER, 'debug_assignment_add', player.index, platform.index) == id)
    remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {id = id, name = name})
  end
  remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {
    id = SELECTED, from = {nauvis = true}, blocks = {
      {active = true, group = LONG_GROUP},
      {active = false, items = {{name = 'stone', min = 9, pos = 2}}},
      {active = true, items = {{name = 'iron-plate', min = 34, pos = 4}}},
    },
  })
end

local function allocated_width(line, name)
  local children = line.children
  local width = (#children - 1) * line.style.horizontal_spacing
  for _, child in ipairs(children) do
    local style = child.style
    width = width + (child == name and style.maximal_width or style.minimal_width)
  end
  return width
end

local function hub_slots(section)
  local fields = {section.group or '', tostring(section.active)}
  for index = 1, section.filters_count do
    local slot = section.get_slot(index)
    if slot and slot.value then
      fields[#fields + 1] = table.concat({index, slot.value.name, slot.value.quality or 'normal', tostring(slot.min),
        slot.request_from or 'planet', slot.import_from and slot.import_from.name or '-'}, '/')
    end
  end
  return table.concat(fields, ',')
end

function reorder.hub_state(hub)
  local parts = {tostring(hub.providing_to_other_platforms), tostring(hub.request_missing_construction_materials)}
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do parts[#parts + 1] = hub_slots(sections.get_section(index)) end
  return table.concat(parts, ';')
end

function reorder.hit_band(holder)
  local bands = {}
  local function collect(parent)
    for _, child in ipairs(parent.children) do
      if child.visible then
        if child.type == 'empty-widget' and child.tags.reorder_offset ~= nil then
          bands[#bands + 1] = child
        else
          collect(child)
        end
      end
    end
  end
  collect(holder)
  return assert(bands[math.ceil(#bands / 2)], 'No native hit bands on ' .. holder.name)
end

function reorder.add_actions(actions, plain, platform, card, find, locator, check, negative)
  local hooks = {}
  local assignment_suffix = '_' .. platform.index .. '_'
  local block_suffix = assignment_suffix .. SELECTED .. '_'
  local assignment_grip = 'shm_ol_assignment_grip' .. assignment_suffix
  local assignment_name = 'shm_ol_assignment_name' .. assignment_suffix
  local group_grip = 'shm_ol_v2_block_grip' .. block_suffix
  local group_name = 'shm_ol_v2_block_name' .. block_suffix
  local registry, sections, world_marker, world_position, counts, idle_calls, idle_tick
  local observer, observer_selection

  local function element(player, name)
    return assert(find(card(player, platform), name), 'Missing reorder control: ' .. name)
  end

  local function select_observer(id)
    assert(remote.call(ADAPTER, 'debug_click', observer.index, assignment_name .. id))
    observer_selection = id
  end

  local function observer_order(label, assignments, blocks)
    check(label .. ': second player sees the shared assignments', assignments,
      sibling_order.assignments(element(observer, 'shm_ol_assignment' .. assignment_suffix .. '1')))
    check(label .. ': second player retains their own selection', true, element(observer, assignment_name .. observer_selection).toggled)
    if observer_selection == SELECTED then
      check(label .. ': second player sees the shared groups', blocks,
        sibling_order.blocks(element(observer, 'shm_ol_v2_block' .. block_suffix .. '1')))
    end
  end

  local function orders(player, label, assignments, blocks)
    local selected = {}
    for id = 1, 3 do
      if element(player, assignment_name .. id).toggled then selected[#selected + 1] = id end
    end
    check(label .. ': assignments / blocks / selected ID', assignments .. ' / ' .. blocks .. ' / ' .. SELECTED,
      sibling_order.assignments(element(player, 'shm_ol_assignment' .. assignment_suffix .. '1')) .. ' / '
        .. sibling_order.blocks(element(player, 'shm_ol_v2_block' .. block_suffix .. '1')) .. ' / ' .. table.concat(selected, ','))
  end

  local function data_unchanged(label)
    check(label .. ': logical assignments, physical blocks, priorities and registry section references', true,
      remote.call(ADAPTER, 'debug_registry', platform.index) == registry)
    local records = helpers.json_to_table(remote.call(ADAPTER, 'debug_v2')).v2[tostring(platform.index)].filters
    local ids = {}
    for index, record in ipairs(records) do ids[index] = record.id end
    check(label .. ': logical filter enumeration remains in ID order', NATURAL, table.concat(ids, ','))
    local group = platform.force.get_logistic_group(LONG_GROUP)
    local slot = group and group.filters[3]
    check(label .. ': vanilla group keeps its member and slot 3', '1/steel-plate/uncommon/71',
      slot and table.concat({#group.members, slot.value.name, slot.value.quality, slot.min}, '/') or '<missing>')
    local hub_sections = platform.hub.get_logistic_sections()
    local same = hub_sections.sections_count == #sections
    for index, before in ipairs(sections) do
      same = same and before.section.valid and before.section == hub_sections.get_section(index)
        and hub_slots(before.section) == before.slots
    end
    check(label .. ': the same real hub sections retain their indices, flags, markers and slots', true, same)
  end

  local function widths(player, label, direction)
    local platform_card = card(player, platform)
    local columns = element(player, 'shm_ol_row_columns_' .. platform.index)
    local list_width, pane_width = columns.children[1].style.maximal_width, columns.children[2].style.maximal_width
    local budget = platform_card.style.maximal_width - platform_card.style.left_padding - platform_card.style.right_padding
    check(label .. ': both columns fit inside the card padding', true, columns.direction == direction
      and (direction == 'horizontal' and list_width + columns.style.horizontal_spacing + pane_width == budget
        or direction == 'vertical' and list_width == budget and pane_width == budget))
    local name, group = element(player, assignment_name .. SELECTED), element(player, group_name .. '1')
    local row = element(player, 'shm_ol_assignment' .. assignment_suffix .. SELECTED)
    local header = element(player, 'shm_ol_v2_block' .. block_suffix .. '1')
    check(label .. ': long assignment name and its controls fit the row', true,
      name.caption == LONG_NAME and name.style.maximal_width > 0
        and allocated_width(name.parent, name) <= row.style.maximal_width)
    check(label .. ': long group name and its controls fit the header', true,
      group.caption == LONG_GROUP and group.style.maximal_width > 0
        and allocated_width(header, group) <= header.style.maximal_width)
  end

  local function hit_element(player, name)
    local control = element(player, name)
    if not control.tags.reorder_grip then return control end
    local band = reorder.hit_band(control)
    assert(band.tags.reorder_offset ~= nil and band.drag_target == player.gui.screen.shm_ol_overview)
    return band
  end

  local function point(player, name)
    local target = locator.prepare(hit_element(player, name))
    local position = locator.position(target)
    locator.clear(target)
    return position
  end

  local function move(position)
    assert(game.simulation.move_cursor{position = position, speed = 1000}, 'Native cursor did not reach the reorder target')
  end

  local function drag(at, source, target, label, assignments, blocks, options)
    options = options or {}
    local release = at + (options.slow and 74 or 9)
    local destination, returned, pressed, stored, meter, hand
    hooks[at] = function(player)
      stored = remote.call(ADAPTER, 'debug_reorder_orders', player.index, platform.index, SELECTED)
      meter = remote.call(ADAPTER, 'debug_reorder_probe', player.index)
      hand = remote.call(ADAPTER, 'debug_cursor_hand', player.index)
      destination = target and point(player, target) or world_position
      returned = options.return_to and point(player, options.return_to)
      move(point(player, source))
    end
    hooks[at + 2] = function()
      game.simulation.mouse_down()
      pressed = game.tick
    end
    hooks[at + 5] = function(player)
      local probe = remote.call(ADAPTER, 'debug_reorder_probe', player.index)
      check(label .. ': only pressing a grip arms the gesture', options.non_grip ~= true, probe.armed)
      local group = source:match('^' .. group_grip .. '(%d+)$')
      local id = group or source:match('^' .. assignment_grip .. '(%d+)$')
      if id then
        check(label .. ': native input armed the identified source', (group and 'block/' or 'assignment/') .. id,
          probe.source_kind .. '/' .. probe.source_index)
      end
      move(destination)
    end
    hooks[release - 1] = function(player)
      local current = remote.call(ADAPTER, 'debug_reorder_orders', player.index, platform.index, SELECTED)
      local sample = remote.call(ADAPTER, 'debug_reorder_probe', player.index)
      check(label .. ': registry order and move calls while the button is down',
        stored.assignments .. '/' .. stored.blocks .. '/0', current.assignments .. '/' .. current.blocks .. '/'
          .. (sample.assignment_moves + sample.block_moves - meter.assignment_moves - meter.block_moves))
      check(label .. ': cursor contents during the gesture', hand, remote.call(ADAPTER, 'debug_cursor_hand', player.index))
      if options.slow or options.changed then
        observer_order(label .. ' before release', stored.assignments, stored.blocks)
      end
      if options.slow then
        check(label .. ': still armed after holding for more than 60 ticks', true,
          game.tick - pressed > 60 and sample.armed)
      end
    end
    hooks[release] = function() game.simulation.mouse_up() end
    if options.return_to then
      hooks[release + 1] = function(player)
        check(label .. ': released before returning', false, remote.call(ADAPTER, 'debug_reorder_probe', player.index).armed)
        move(returned)
      end
    end
    hooks[release + 3] = function(player)
      orders(player, label, assignments, blocks)
      observer_order(label .. ' after release', assignments, blocks)
      local sample = remote.call(ADAPTER, 'debug_reorder_probe', player.index)
      check(label .. ': no gesture remains after release', false, sample.armed)
      check(label .. ': assignment moves / group moves on release', options.commits or '0/0',
        (sample.assignment_moves - meter.assignment_moves) .. '/' .. (sample.block_moves - meter.block_moves))
      check(label .. ': cursor contents after release', hand, remote.call(ADAPTER, 'debug_cursor_hand', player.index))
      if options.changed then data_unchanged(label) end
    end
  end

  local function start_idle(player)
    counts = remote.call(ADAPTER, 'debug_overview_counts', player.index)
    idle_calls = remote.call(ADAPTER, 'debug_reorder_probe', player.index).calls
    idle_tick = game.tick
  end
  local function end_idle(player, label)
    local now = remote.call(ADAPTER, 'debug_overview_counts', player.index)
    local calls = remote.call(ADAPTER, 'debug_reorder_probe', player.index).calls - idle_calls
    local ticks = game.tick - idle_tick
    log(('ORBITAL_REORDER_IDLE %s: ticks=%d handlers=%d hub_reads=%d renders=%d'):format(
      label, ticks, calls, now.reads - counts.reads, now.renders - counts.renders))
    check(label .. ': ticks / calls into reorder gesture handlers', '60/0', ticks .. '/' .. calls)
  end

  actions[#actions + 1] = {
    id = 'reorder-collapse-plain', locate_at = 4034, click_at = 4038,
    before = function(player)
      reorder.started = game.tick
      seed(player, platform)
      local frame = player.gui.screen.shm_ol_overview
      world_marker = player.gui.screen.add{type = 'label', caption = 'Reorder world point', ignored_by_interaction = true}
      world_marker.style.size = 8
      world_marker.location = {x = frame.location.x + frame.style.maximal_width + 48, y = frame.location.y + 360}
    end,
    element = function(player) return find(card(player, plain), 'shm_ol_row_toggle') end,
  }
  actions[#actions + 1] = {
    id = 'reorder-expand', locate_at = 4046, click_at = 4050,
    element = function(player) return element(player, 'shm_ol_row_toggle') end,
    after = function()
      world_position = assert(game.simulation.get_widget_position{type = 'label', text = world_marker.caption})
      world_marker.destroy()
    end,
  }
  actions[#actions + 1] = {
    id = 'reorder-select', locate_at = 4058, click_at = 4062, hooks = hooks,
    element = function(player) return element(player, assignment_name .. SELECTED) end,
    after = function(player)
      orders(player, 'Before dragging', NATURAL, NATURAL)
      widths(player, 'Wide overview', 'horizontal')
      observer = game.simulation.create_test_player{name = 'Reorder observer'}
      assert(observer and observer.index ~= player.index)
      observer.force = player.force
      game.simulation.camera_player = player
      remote.call(ADAPTER, 'debug_modal_open', observer.index, true)
      remote.call(ADAPTER, 'debug_stock_widgets', observer.index, platform.index, SELECTED)
      select_observer(TRASH_CASE)
      registry = remote.call(ADAPTER, 'debug_registry', platform.index)
      sections = {}
      local hub_sections = platform.hub.get_logistic_sections()
      for i = 1, hub_sections.sections_count do
        local section = hub_sections.get_section(i)
        sections[i] = {section = section, slots = hub_slots(section)}
      end
      remote.call(ADAPTER, 'debug_slot_writes', platform.hub.unit_number)
      remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'start')
    end,
  }
  hooks[150] = function(player)
    remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'start')
    start_idle(player)
  end
  hooks[210] = function(player)
    end_idle(player, 'Before the first grip gesture')
    remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'stop')
  end
  drag(4069, assignment_grip .. '1', assignment_name .. '1', 'Dropping on the same row', NATURAL, NATURAL)
  drag(4083, assignment_name .. SELECTED, assignment_name .. '3', 'Pressing the name instead of its grip', NATURAL, NATURAL, {non_grip = true})
  drag(4097, group_grip .. '1', assignment_name .. '3', 'Dragging a group to the assignments column', NATURAL, NATURAL)
  drag(4111, assignment_grip .. '1', group_name .. '3', 'Dragging an assignment to the groups column', NATURAL, NATURAL)
  drag(4125, assignment_grip .. '1', nil, 'World release, then return to another row without pressing', NATURAL, NATURAL,
    {return_to = assignment_name .. '3'})
  drag(4139, group_grip .. '1', nil, 'World release, then return to another header without pressing', NATURAL, NATURAL,
    {return_to = group_name .. '3'})
  hooks[4152] = function() move(world_position) end
  hooks[4153] = start_idle
  hooks[4213] = function(player) end_idle(player, 'After cancelling outside the overview') end
  drag(4214, assignment_grip .. '1', assignment_name .. '3', 'Moving assignment A onto C', MOVED, NATURAL, {changed = true, commits = '1/0'})
  drag(4228, assignment_grip .. '1', assignment_name .. '2', 'Returning assignment A onto B', NATURAL, NATURAL, {commits = '1/0'})
  hooks[4241] = function() select_observer(SELECTED) end
  drag(4242, group_grip .. '1', group_name .. '3', 'Moving group A onto C after a long hold', NATURAL, MOVED,
    {changed = true, slow = true, commits = '0/1'})
  local final_source = negative and group_name or group_grip
  drag(4322, final_source .. '1', group_name .. '2', 'Returning group A onto B', NATURAL, NATURAL, {commits = '0/1'})
  hooks[4335] = function() move(world_position) end
  hooks[4336] = start_idle
  hooks[4396] = function(player)
    end_idle(player, 'After the last release')
    check('The test counter saw the native reorder gestures', true,
      remote.call(ADAPTER, 'debug_reorder_probe', player.index, 'stop').calls > 0)
    local writes = remote.call(ADAPTER, 'debug_slot_writes')
    check('All native reorder gestures and the following idle interval write / clear no hub slots', '0/0',
      writes.set .. '/' .. writes.clear)
  end
  actions[#actions + 1] = {
    id = 'reorder-narrow', locate_at = 4398, click_at = 4402,
    element = function(player) return element(player, 'shm_ol_row_name') end,
    after = function(player)
      check('Opening the hub presents the narrow overview', 560, player.gui.screen.shm_ol_overview.style.minimal_width)
      widths(player, 'Narrow overview', 'vertical')
      player.opened = nil
    end,
  }
  local third = assignment_suffix .. TRASH_CASE .. '_'
  local function trash_order(player)
    return sibling_order.blocks(element(player, 'shm_ol_v2_block' .. third .. '1'))
  end
  actions[#actions + 1] = {
    id = 'select-trash-case', locate_at = 4414, click_at = 4418,
    before = function(player)
      remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {
        id = TRASH_CASE, from = {nauvis = true}, blocks = {
          {active = true, items = {{name = 'coal', min = 11, pos = 1}}},
          {active = false, items = {{name = 'stone-brick', min = 22, pos = 2}}},
          {active = true, items = {{name = 'copper-plate', min = 33, pos = 3}}},
        },
      })
    end,
    element = function(player) return element(player, assignment_name .. TRASH_CASE) end,
    after = function(player) check('The deletion case starts with physical groups A,B,C', NATURAL, trash_order(player)) end,
  }
  local first_header
  hooks[4426] = function(player)
    first_header = point(player, 'shm_ol_v2_block_name' .. third .. '1')
    move(point(player, 'shm_ol_v2_block_grip' .. third .. '3'))
  end
  hooks[4430] = function() game.simulation.mouse_down() end
  hooks[4433] = function() move(first_header) end
  hooks[4442] = function() game.simulation.mouse_up() end
  hooks[4447] = function(player) check('Dragging C onto A displays C,A,B before deletion', '3,1,2', trash_order(player)) end
  actions[#actions + 1] = {
    id = 'trash-physical-a', locate_at = 4450, click_at = 4454,
    element = function(player) return element(player, 'shm_ol_v2_block_trash' .. third .. '1') end,
    after = function(player)
      check('Deleting A from C,A,B leaves C,B with physical indices 2,1', '2,1', trash_order(player))
      local board = 'shm_ol_v2_quota' .. third
      local active = 'shm_ol_v2_block_active' .. third
      local copper = element(player, board .. '2__slot_3')
      local brick = element(player, board .. '1__slot_2')
      check('C and B keep their original slots, minima and active flags after A is deleted',
        'item/copper-plate/33/true / item/stone-brick/22/false',
        copper.sprite .. '/' .. element(player, board .. '2__count_3').caption .. '/' .. tostring(element(player, active .. '2').state) .. ' / '
          .. brick.sprite .. '/' .. element(player, board .. '1__count_2').caption .. '/' .. tostring(element(player, active .. '1').state))
      check('The trash leaves the same assignment selected', true, element(player, assignment_name .. TRASH_CASE).toggled)
    end,
  }
  actions[#actions + 1] = {
    id = 'return-to-long-group', locate_at = 4462, click_at = 4466,
    element = function(player) return element(player, assignment_name .. SELECTED) end,
    after = function(player)
      orders(player, 'Terminal PNG with both grips and the long names', NATURAL, NATURAL)
      check('The restored wide overview shows the long group and both production grips for the PNG', true,
        element(player, group_name .. '1').caption == LONG_GROUP and element(player, assignment_name .. SELECTED).caption == LONG_NAME
          and element(player, group_grip .. '1').visible and element(player, assignment_grip .. SELECTED).visible
          and element(player, 'shm_ol_row_columns_' .. platform.index).direction == 'horizontal')
    end,
  }
end

return reorder
