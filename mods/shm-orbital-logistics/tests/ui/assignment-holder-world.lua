local ADAPTER = 'shm-orbital-ui-tests'
local TARGET, CONTROL, SHARED, EMPTY = 'SOME_DEL', 'SOME_DEL control', 'D Shared', 'A Empty'
local CONTROLLER_ROUND = 60
local COPPER_ACTIVE = {active = true, both = true, loaded = true}
local options = require('run-options')
local phase, show_at, awaiting_close, closed

local function mark(text)
  log('ASSIGNMENT_HOLDER ' .. options.run_id .. ' ' .. text)
end

local function link(block, name)
  remote.call(ADAPTER, 'debug_group', storage.player, storage.hub.surface.platform.index, storage.assignment, block, name, false)
end

local function clear_active_block()
  link(1, '')
  remote.call(ADAPTER, 'debug_board_set', storage.player, storage.hub.surface.platform.index, storage.assignment, 1, {})
end

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

local function slot_values(slot)
  local value = slot and slot.value
  if not value then return false end
  return {
    value.type or 'item', value.name, name_of(value.quality) or false, value.comparator or false,
    slot.min or false, slot.max or false, name_of(slot.import_from) or false,
    slot.request_from or false, slot.minimum_delivery_count or false,
  }
end

local function group_filters(group)
  local slots = {}
  for index, slot in pairs(group.filters) do slots[index] = slot_values(slot) end
  return helpers.table_to_json(slots)
end

local function hub_layout(hub)
  local rows = {hub.providing_to_other_platforms, hub.request_missing_construction_materials}
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual then
      local row = {section.group, section.active, section.multiplier}
      for pos = 1, section.filters_count do
        row[#row + 1] = slot_values(section.get_slot(pos))
      end
      rows[#rows + 1] = row
    else
      rows[#rows + 1] = 'automatic'
    end
  end
  return helpers.table_to_json(rows)
end

local function no_requests(entity)
  for _, point in pairs(entity.get_logistic_point() or {}) do
    assert(not next(point.filters or {}) and not next(point.targeted_items_deliver or {}),
      entity.name .. ' #' .. tostring(entity.unit_number) .. ' has compiled filters or incoming items')
  end
end

local function check_group(name, item, quality, minimum, native)
  local hub = storage.hub
  local group = assert(hub.force.get_logistic_group(name), 'Missing force group: ' .. name)
  local filter = group.filters[1]
  assert(filter and filter.value and filter.value.name == item and name_of(filter.value.quality) == quality and filter.min == minimum
    and group_filters(group) == storage.filters[name],
    'Filters of ' .. name .. ' changed')
  local found = false
  for _, member in pairs(group.members) do
    assert(member.valid and member.group == name, 'Invalid member of ' .. name)
    if member == native then
      found = true
    else
      assert(member.owner ~= hub and not member.active, 'An assignment added a hub section or an active member of ' .. name)
      no_requests(member.owner)
    end
  end
  if native then
    assert(found and native.owner == hub, 'Lost the vanilla hub member of ' .. name)
  end
end

local function check_world(stage)
  local hub = storage.hub
  assert(hub.valid and hub.surface.platform.hub == hub, 'Lost the original platform hub')
  local names = hub.force.get_logistic_groups()
  table.sort(names)
  assert(table.concat(names, '|') == table.concat({EMPTY, SHARED, TARGET, CONTROL}, '|'), 'Unexpected picker rows: ' .. table.concat(names, '|'))
  assert(not next(hub.force.get_logistic_group(EMPTY).filters), 'The empty control group acquired filters')
  check_group(TARGET, 'copper-plate', 'uncommon', 23)
  check_group(CONTROL, 'copper-plate', 'uncommon', 23, storage.control)
  check_group(SHARED, 'iron-plate', 'normal', 17, storage.shared)
  assert(storage.shared.active and not storage.control.active and storage.control.multiplier == 3, 'Vanilla section flags or multiplier changed')
  local layout = hub_layout(hub)
  local expected = COPPER_ACTIVE[stage] and storage.with_copper or storage.without_copper
  assert(layout == expected, stage .. ': hub settings, sections or slots changed: ' .. layout .. '; expected ' .. expected)
  for _, surface in pairs(game.surfaces) do
    for _, chest in pairs(surface.find_entities_filtered{type = 'logistic-container', force = hub.force}) do
      no_requests(chest)
    end
  end
end

local function seed(player)
  local force = player.force
  force.research_all_technologies()
  local platform = assert(force.create_space_platform{name = 'Assignment holder', planet = 'nauvis', starter_pack = 'space-platform-starter-pack'})
  platform.apply_starter_pack()
  local hub = assert(platform.hub)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if sections.get_section(index).is_manual then assert(sections.remove_section(index)) end
  end
  storage.shared = assert(sections.add_section(SHARED))
  storage.shared.set_slot(1, {value = {type = 'item', name = 'iron-plate', quality = 'normal'}, min = 17})
  storage.control = assert(sections.add_section(CONTROL))
  storage.control.set_slot(1, {value = {type = 'item', name = 'copper-plate', quality = 'uncommon'}, min = 23})
  storage.control.active, storage.control.multiplier = false, 3
  force.create_logistic_group(EMPTY)
  storage.filters = {}
  for _, name in ipairs{SHARED, CONTROL} do
    storage.filters[name] = group_filters(assert(force.get_logistic_group(name), 'Could not seed ' .. name))
  end
  storage.hub, storage.player, storage.run_id = hub, player.index, options.run_id
  storage.assignment = remote.call(ADAPTER, 'debug_assignment_add', player.index, platform.index)
  remote.call(ADAPTER, 'debug_assignment', player.index, platform.index, {
    id = storage.assignment, kind = 'reserve', source = 'platforms', blocks = {
      {active = true, items = {{name = 'copper-plate', quality = 'uncommon', min = 23}}},
      {active = false, items = {}}, {active = false, items = {}},
    },
  })
  storage.with_copper = hub_layout(hub)
  link(1, TARGET)
  storage.filters[TARGET] = group_filters(assert(force.get_logistic_group(TARGET), 'The assignment did not create ' .. TARGET))
  clear_active_block()
  storage.without_copper = hub_layout(hub)
  assert(storage.with_copper ~= storage.without_copper, 'An active copper quota must change the hub compared with an empty board')
  link(3, SHARED)
end

local function show(stage)
  phase, show_at = stage, game.tick + CONTROLLER_ROUND + 1
end

local function advance()
  if phase == 'baseline' then
    link(1, TARGET)
    show('active')
  elseif phase == 'active' then
    link(2, options.negative and EMPTY or TARGET)
    show('both')
  elseif phase == 'both' then
    check_world(phase)
    storage.saved = true
    phase = 'saving'
    mark('saving')
    game.auto_save('assignment-holder')
  elseif phase == 'loaded' then
    clear_active_block()
    show('disabled')
  elseif phase == 'disabled' then
    link(2, '')
    show('unlinked')
  elseif phase == 'unlinked' then
    check_world(phase)
    phase = 'done'
    mark('verified')
  end
end

script.on_event(defines.events.on_gui_closed, function(event)
  if awaiting_close and event.player_index == storage.player and event.gui_type == defines.gui_type.entity and event.entity == storage.hub then
    awaiting_close, closed = false, true
    mark('closed ' .. phase)
  end
end)

script.on_event(defines.events.on_tick, function(event)
  if not phase then
    if storage.run_id then
      assert(storage.saved and storage.run_id == options.run_id, 'Loaded the wrong assignment-holder save')
      local group = assert(storage.hub.force.get_logistic_group(TARGET), 'Missing ' .. TARGET .. ' at the first tick of the reader')
      mark('first tick members ' .. #group.members)
      check_world('loaded')
      show('loaded')
    else
      local player = game.connected_players[1]
      if not player then return end
      assert(not game.simulation and not game.is_multiplayer(), 'Expected an ordinary single-player map')
      seed(player)
      show('baseline')
    end
  elseif closed then
    closed = false
    advance()
  end
  if show_at and event.tick >= show_at then
    local player = assert(game.get_player(storage.player))
    if not player.connected then return end
    check_world(phase)
    local hub = storage.hub
    if player.controller_type ~= defines.controllers.remote or player.surface ~= hub.surface then
      player.set_controller{type = defines.controllers.remote, surface = hub.surface, position = hub.position}
    end
    player.opened = hub
    assert(player.opened == hub and player.opened_gui_type == defines.gui_type.entity, 'Could not open the vanilla hub at ' .. phase)
    show_at, awaiting_close = nil, true
    mark('window ' .. phase)
  end
end)
