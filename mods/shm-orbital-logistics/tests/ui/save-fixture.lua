local PLATFORM_NAME = 'Persistence probe'
local FREIGHT = {
  id = 1, name = 'Vulcanus freight', kind = 'transport', from = 'nauvis', to = 'vulcanus',
  source = 'any', sink = 'platforms', active = true, status = 'state-transport-source',
  item = 'iron-plate', quality = 'rare', pos = 7, min = 137,
}
local RELAY = {
  id = 2, name = 'Gleba relay', kind = 'depot', from = 'gleba', supply = 'planet', proxy = true,
  group = 'Relay stock', active = false, status = 'state-depot-held',
  item = 'copper-plate', quality = 'uncommon', pos = 1, min = 43,
}
local SPARE = { item = 'steel-plate', quality = 'uncommon', pos = 3, min = 19, active = false }
local ASSIGNMENTS = { FREIGHT, RELAY }
local EDIT_EVENTS = { text = 'on_gui_text_changed', elem_value = 'on_gui_elem_changed', state = 'on_gui_checked_state_changed' }
local LEGACY_PANEL = 'shm_ol_panel'
local LEGACY_LINES = 'shm_ol_lines'
local SAVE_PROBE = 'shm_ol_save_probe'
local PROBE_SIGNAL = 'signal-0'
local PROBE_ZERO, PROBE_NUMBER, PROBE_WRONG_NUMBER = 0, 12345, 7
local PROBE_SECTIONS = 'active/-/0,active/virtual:signal-0/0/1,active/virtual:signal-0/12345/1'
local MARKER_TAG, MARKER_SPAN = 2 ^ 29, 2 ^ 13
local NEIGHBOUR_NAME = 'Persistence neighbour'
local RENAMED_GROUP = 'Player renamed'
local LOST_ASSIGNMENT = 7
local RELAY_COPY = 'copper-plate|uncommon@1/43'
local UPGRADE_STATE = table.concat({
  '-/-/-/true',
  '-/copper-plate/5/-/true',
  '-/iron-plate/0/-/false',
  '-/virtual:signal-0/0/-/true',
  '-/virtual:signal-0/12345/-/true',
  '-/virtual:signal-lock/iron-plate/0/false',
  '-/virtual:signal-unlock/iron-plate/137/true',
  RENAMED_GROUP .. '/stone-brick/4/-/true',
  'groups=' .. RENAMED_GROUP .. ',Relay stock',
}, ';')
local FREIGHT_SECTIONS = {
  req = { signal = 'signal-unlock', minimum = FREIGHT.min },
  hold = { signal = 'signal-lock', minimum = 0 },
}
local filters = require('prototypes.filters')
local group_holders = require('prototypes.group_holders')
local marker = require('prototypes.marker')
local gui = require('src.gui.engine')
local apply = require('src.gui.modal.shared.apply')
local legacy_seed = require('tests.ui.legacy-seed')
local sibling_order = require('tests.e2e.support.sibling_order')
local section_cleanup = require('prototypes.section_cleanup')
local character
local fixture = {}

local function equal(label, actual, expected)
  assert(actual == expected, label .. ': expected ' .. tostring(expected) .. ', got ' .. tostring(actual))
end

local function only(label, entries, index)
  local entry = assert(entries and entries[index], label .. ': missing index ' .. index)
  for occupied in pairs(entries) do equal(label .. ' occupied index', occupied, index) end
  return entry
end

local function control(root, name)
  local full_name = 'shm_ol_' .. name
  local function find(parent)
    if parent.name == full_name then return parent end
    for _, child in ipairs(parent.children) do
      local found = find(child)
      if found then return found end
    end
  end
  return assert(find(root), 'Missing GUI element: ' .. full_name)
end

local function edit(root, name, property, value)
  local element = control(root, name)
  assert(element.enabled and element.visible, 'GUI element is unavailable: ' .. name)
  if property then element[property] = value end
  local event = EDIT_EVENTS[property] or 'on_gui_click'
  assert(gui.dispatch(event, { element = element, player_index = element.player_index, button = defines.mouse_button_type.left }),
    'GUI element did not handle ' .. event .. ': ' .. name)
end

local function open_card(player, index)
  if not gui.modal_open(player.index) then gui.toggle_modal(player) end
  local frame = assert(player.gui.screen.shm_ol_overview, 'Missing overview window')
  assert(frame.visible, 'Overview window is hidden')
  local row = control(frame, 'row_' .. index)
  if control(row, 'row_toggle').sprite == 'utility/expand' then edit(row, 'row_toggle') end
  return row
end

local function configure(player, row, index, spec)
  local id = '_' .. index .. '_' .. spec.id
  edit(row, 'assignment_add_' .. index)
  edit(row, 'assignment_pencil' .. id)
  edit(row, 'assignment_edit' .. id, 'text', spec.name)
  edit(row, 'assignment_kind' .. id)
  edit(row, 'assignment_pick' .. id .. '_' .. spec.kind)
  edit(row, 'v2_from' .. id .. '__add_0', 'elem_value', spec.from)
  if spec.kind == 'transport' then
    edit(row, 'v2_to' .. id .. '__add_0', 'elem_value', spec.to)
    edit(row, 'v2_source' .. id .. '__3', 'state', true)
    edit(row, 'v2_sink' .. id .. '__2', 'state', true)
  else
    edit(row, 'v2_supply' .. id .. '__2', 'state', true)
    edit(row, 'v2_proxy' .. id, 'state', spec.proxy)
  end
  local block = id .. '_1'
  edit(row, 'v2_quota' .. block .. '__slot_' .. spec.pos .. '_0', 'elem_value', { name = spec.item, quality = spec.quality })
  edit(player.gui.screen, 'amount_value', 'text', tostring(spec.min))
  edit(player.gui.screen, 'amount_confirm')
  if spec.group then
    edit(row, 'v2_block_pencil' .. block)
    edit(player.gui.screen, 'group_name', 'text', spec.group)
    edit(player.gui.screen, 'group_confirm')
    edit(row, 'v2_block_active' .. block, 'state', spec.active)
  elseif spec == FREIGHT then
    edit(row, 'v2_group_add' .. id)
    edit(row, 'v2_block_active' .. id .. '_2', 'state', false)
    assert(apply.board_set(player, index, spec.id, 2, {
      {name = SPARE.item, quality = SPARE.quality, pos = SPARE.pos, min = SPARE.min},
    }), 'Could not configure the second freight block')
  end
end

local function probe_value(minimum)
  local value = { type = 'virtual', name = PROBE_SIGNAL }
  if minimum ~= PROBE_ZERO then value.quality = 'normal' end
  return { value = value, min = minimum }
end

local function slot_text(slot)
  local value = slot and slot.value
  if not value then return '-' end
  return value.type .. ':' .. value.name .. '/' .. tostring(slot.min)
end

local function probe_sections(platform)
  local parts, places = {}, {}
  local sections = platform.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == '' and marker.read(section) == nil then
      parts[#parts + 1] = (section.active and 'active' or 'inactive') .. '/' .. slot_text(section.get_slot(1)) .. '/' .. section.filters_count
      places[#places + 1] = tostring(index)
    end
  end
  return table.concat(parts, ','), table.concat(places, ',')
end

local function probe_slot(section, minimum)
  assert(section.set_slot(1, probe_value(minimum)) == nil, 'Probe slot ' .. minimum .. ' was not written')
  equal('probe slot ' .. minimum, slot_text(section.get_slot(1)), 'virtual:' .. PROBE_SIGNAL .. '/' .. minimum)
end

local function controller_name(player)
  for name, number in pairs(defines.controllers) do
    if number == player.controller_type then return name end
  end
  return tostring(player.controller_type)
end

local function seed_legacy_roots(player)
  local relative, screen = player.gui.relative, player.gui.screen
  local anchor = { gui = defines.relative_gui_type.space_platform_hub_gui, position = defines.relative_gui_position.bottom }
  local seeded = {
    relative.add({ type = 'frame', name = LEGACY_PANEL, caption = 'Legacy hub panel', anchor = anchor }),
    relative.add({ type = 'frame', name = SAVE_PROBE, caption = 'Save probe', anchor = anchor }),
  }
  local corner = { x = 0, y = 0 }
  for _, name in ipairs({ LEGACY_PANEL, LEGACY_LINES }) do
    local frame = screen.add({ type = 'frame', name = name, direction = 'vertical' })
    frame.location = corner
    seeded[#seeded + 1] = frame
  end
  for _, frame in ipairs(seeded) do
    equal('owner of the seeded element ' .. frame.name, frame.get_mod(), script.mod_name)
  end
end

function fixture.setup(player_index, before_group_holders)
  if before_group_holders then group_holders.sync = function() end end
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  assert(not player.force.get_logistic_group(RELAY.group), 'Fixture group already exists: ' .. RELAY.group)
  seed_legacy_roots(player)
  player.force.research_all_technologies()
  local platform = assert(player.force.create_space_platform{
    name = PLATFORM_NAME, planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
  }, 'Could not create fixture platform')
  platform.apply_starter_pack()
  platform.paused = true
  local hub = assert(platform.hub, 'Missing fixture hub')
  hub.destructible = false
  hub.request_missing_construction_materials = false
  for _, minimum in ipairs({ PROBE_ZERO, PROBE_NUMBER }) do
    probe_slot(assert(hub.get_logistic_sections().add_section(), 'Could not add a probe section'), minimum)
  end
  local row = open_card(player, platform.index)
  for _, spec in ipairs(ASSIGNMENTS) do configure(player, row, platform.index, spec) end
  return platform.index
end

function fixture.reorder(player_index, platform_index)
  local player = assert(game.get_player(player_index))
  local platform = player.force.platforms[platform_index]
  local source = filters.block_guard(assert(filters.block(platform, FREIGHT.id, 1)), 1)
  local target = filters.block_guard(assert(filters.block(platform, FREIGHT.id, 2)), 2)
  assert(apply.assignment_move(player, platform_index, FREIGHT.id, RELAY.id), 'Could not move the freight below the relay')
  assert(apply.block_move(player, platform_index, FREIGHT.id, 1, source, 2, target), 'Could not move the freight block')
end

local function erase_order(platform)
  local entry = assert(storage.v2[platform.index])
  entry.assignment_order = nil
  for _, filter in pairs(entry.filters) do
    for _, block in ipairs(filter.blocks) do block.editor_position = nil end
  end
end

local function check_places(label, places, expected)
  assert(type(places) == 'table', label .. ' is missing')
  local names = {}
  for name, selected in pairs(places) do
    equal(label .. ' flag for ' .. name, selected, true)
    names[#names + 1] = name
  end
  table.sort(names)
  equal(label, table.concat(names, ','), expected)
end

local function check_item(label, value, minimum, spec, expected_minimum)
  assert(value, label .. ': missing item')
  equal(label .. ' item', value.name, spec.item)
  equal(label .. ' quality', value.quality, spec.quality)
  equal(label .. ' minimum', minimum, expected_minimum)
end

local function copy_text(items)
  local parts = {}
  for _, entry in ipairs(items or {}) do
    parts[#parts + 1] = entry.name .. '|' .. tostring(entry.quality) .. '@' .. tostring(entry.pos) .. '/' .. tostring(entry.min)
  end
  return table.concat(parts, ',')
end

local function check_registry(platform)
  local assignments = filters.list(platform)
  equal('registry assignment count', #assignments, #ASSIGNMENTS)
  for _, spec in ipairs(ASSIGNMENTS) do
    local saved = assignments[spec.id]
    local label = 'registry assignment ' .. spec.id
    for _, field in ipairs{ 'id', 'name', 'kind', 'source', 'sink', 'supply', 'proxy' } do
      if spec[field] ~= nil then equal(label .. ' ' .. field, saved[field], spec[field]) end
    end
    check_places(label .. ' From', saved.from, spec.from)
    if spec.to then check_places(label .. ' To', saved.to, spec.to) end
    equal(label .. ' physical block count', #saved.blocks, spec == FREIGHT and 2 or 1)
    local block = saved.blocks[1]
    equal(label .. ' block active', block.active, spec.active)
    equal(label .. ' block group', block.group, spec.group)
    if spec == FREIGHT then
      local spare = saved.blocks[2]
      equal(label .. ' second physical block enabled', spare.active, false)
      equal(label .. ' second physical block group', spare.group, nil)
      local extra = only(label .. ' second board entries', spare.items, 1)
      equal(label .. ' second board position', extra.pos, SPARE.pos)
      check_item(label .. ' second board', extra, extra.min, SPARE, SPARE.min)
    end
    if spec.active then
      local entry = only(label .. ' board entries', block.items, 1)
      equal(label .. ' board position', entry.pos, spec.pos)
      check_item(label .. ' board', entry, entry.min, spec, spec.min)
      local resolved = only(label .. ' resolved items', saved.items, 1)
      check_item(label .. ' resolved', resolved, resolved.min, spec, spec.min)
    else
      assert(type(saved.items) == 'table', label .. ' resolved items are missing')
      equal(label .. ' resolved item in disabled block', next(saved.items), nil)
    end
  end
end

local function check_copy(platform)
  for _, spec in ipairs(ASSIGNMENTS) do
    if spec.group then
      local saved = filters.list(platform)[spec.id]
      local block = only('registry assignment ' .. spec.id .. ' blocks', saved.blocks, 1)
      equal('copy of the linked items of assignment ' .. spec.id, copy_text(block.snapshot), RELAY_COPY)
    end
  end
end

local function check_logistic_slots(platform)
  local group = assert(platform.force.get_logistic_group(RELAY.group), 'Missing force logistic group: ' .. RELAY.group)
  local member = only('vanilla uses of the linked, switched-off relay block', group.members, 1)
  equal('relay group holder', member.owner.name, 'shm-ol-group-holder')
  equal('relay holder section active', member.active, false)
  local stock = only(RELAY.group .. ' filters', group.filters, RELAY.pos)
  check_item(RELAY.group, stock.value, stock.min, RELAY, RELAY.min)

  local sections, found = platform.hub.get_logistic_sections(), {}
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local name = 'hub section ' .. index .. ' ' .. section.group
    assert(not filters.is_service(section.group), 'A section of the hub still carries a service name: ' .. section.group)
    local mark = marker.read(section)
    if mark and mark.platform_index == platform.index and mark.id == FREIGHT.id then
      local want = assert(FREIGHT_SECTIONS[mark.base], 'Unexpected role of a service section: ' .. tostring(mark.base))
      found[mark.base] = true
      equal(name .. ' group', section.group, '')
      equal(name .. ' slot count', section.filters_count, 2)
      local marked, item = section.get_slot(1), section.get_slot(2)
      equal(name .. ' marker signal', marked.value.type .. ':' .. marked.value.name, 'virtual:' .. want.signal)
      equal(name .. ' marker number', marked.min, MARKER_TAG + platform.index * MARKER_SPAN + FREIGHT.id)
      check_item(name, item.value, item.min, FREIGHT, want.minimum)
      equal(name .. ' request source', item.request_from or 'planet', want.minimum > 0 and 'planet' or 'all')
      equal(name .. ' import planet', item.import_from and item.import_from.name, want.minimum > 0 and FREIGHT.from or nil)
      equal(name .. ' active', section.active, want.minimum > 0)
    end
  end
  for base in pairs(FREIGHT_SECTIONS) do
    assert(found[base], 'Missing service section of the freight: ' .. base)
  end
  for name in pairs(platform.force.get_logistic_groups()) do
    assert(not filters.is_service(name), 'The force still lists a service group: ' .. name)
  end
end

function fixture.after_load(player_index, platform_index, applied)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  local entry = storage.v2 and storage.v2[platform_index]
  local sections = platform.hub.get_logistic_sections()
  local alive, lost, pointed, alien = 0, 0, {}, 0
  for id, refs in pairs(entry and entry.sections or {}) do
    for role, section in pairs(refs) do
      if section and section.valid then
        alive = alive + 1
        local ok, group, code, same = pcall(function()
          return section.group, section.get_slot(1).min, section == sections.get_section(section.index)
        end)
        pointed[#pointed + 1] = id .. '.' .. role .. '='
          .. tostring(ok and (group == '' and 'unnamed' or 'named') .. '/' .. tostring(code) .. '/same=' .. tostring(same) or 'unreadable')
        if not same then alien = alien + 1 end
      else
        lost = lost + 1
      end
    end
  end
  table.sort(pointed)
  assert(applied > 0 or alien == 0, 'A saved section reference is not the section the hub returns before the first pass: ' .. alien)
  local parts = {}
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local mark = marker.read(section)
    if mark and mark.platform_index == platform_index then
      local slot = section.get_slot(1)
      parts[#parts + 1] = mark.kind .. ' ' .. mark.base .. ':' .. tostring(slot.value.type) .. '/'
        .. tostring(slot.value.name) .. '/q=' .. tostring(slot.value.quality) .. '/cmp=' .. tostring(slot.value.comparator)
        .. '/min=' .. tostring(slot.min) .. '/slots=' .. section.filters_count .. '/active=' .. tostring(section.active)
        .. '/group=' .. section.group
    end
  end
  table.sort(parts)
  return 'refs=' .. alive .. '/' .. lost .. '[' .. table.concat(pointed, ',') .. '] applied=' .. applied .. ' '
    .. table.concat(parts, ' ')
end

local function check_picker(row, name, planet)
  local children = control(row, name).children
  equal(name .. ' picker slot count', #children, 2)
  equal(name .. ' planet slot', children[1].type, 'sprite-button')
  equal(name .. ' planet sprite', children[1].sprite, 'space-location/' .. planet)
  equal(name .. ' free slot', children[2].type, 'choose-elem-button')
end

local function check_board(row, block, spec)
  local board = 'v2_quota' .. block
  local slot = control(row, board .. '__slot_' .. spec.pos)
  equal(board .. ' block enabled', control(row, 'v2_block_active' .. block).state, spec.active)
  equal(board .. ' sprite', slot.sprite, 'item/' .. spec.item)
  equal(board .. ' quality', slot.quality and slot.quality.name, spec.quality)
  equal(board .. ' slot enabled', slot.enabled, spec.active)
  equal(board .. ' minimum', control(row, board .. '__count_' .. spec.pos).caption, tostring(spec.min))
end

local function check_gui(row, index, spec, order)
  local id = '_' .. index .. '_' .. spec.id
  local name = 'assignment_name' .. id
  equal(name .. ' caption', control(row, name).caption, spec.name)
  edit(row, name)
  equal(name .. ' selected', control(row, name).toggled, true)
  equal(name .. ' kind sprite', control(row, 'assignment_kind' .. id).sprite, 'shm-ol-kind-' .. spec.kind)
  check_picker(row, 'v2_from' .. id, spec.from)
  if spec.to then check_picker(row, 'v2_to' .. id, spec.to) end
  for _, field in ipairs{ 'source', 'sink', 'supply' } do
    if spec[field] then
      local selected = {}
      for _, radio in ipairs(control(row, 'v2_' .. field .. id).children) do
        if radio.state then selected[#selected + 1] = tostring(radio.caption[1]) end
      end
      equal(name .. ' checked ' .. field, table.concat(selected, ','), 'shm-orbital-logistics.' .. field .. '-' .. spec[field])
    end
  end
  if spec.proxy ~= nil then equal(name .. ' proxy', control(row, 'v2_proxy' .. id).state, spec.proxy) end
  local block = id .. '_1'
  local block_order
  if spec == FREIGHT then
    block_order = sibling_order.blocks(control(row, 'v2_block' .. block))
    equal('editor order of the two physical freight blocks', block_order, order)
    check_board(row, id .. '_2', SPARE)
  end
  check_board(row, block, spec)
  if spec.group then equal(name .. ' group caption', control(row, 'v2_block_name' .. block).caption, spec.group) end
  local status = control(row, 'assignment_status').caption
  equal(name .. ' status', status[4] and status[4][1], 'shm-orbital-logistics.' .. spec.status)
  return block_order
end

function fixture.check(player_index, platform_index, close_after, legacy)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local platform = player.force.platforms[platform_index]
  assert(platform and platform.valid and platform.hub and platform.hub.valid, 'Missing saved platform or hub: ' .. tostring(platform_index))
  equal('saved platform name', platform.name, PLATFORM_NAME)
  local problems = {}
  local function attempt(body)
    local ok, message = pcall(body)
    if not ok then problems[#problems + 1] = tostring(message) end
  end
  attempt(function()
    check_registry(platform)
    check_logistic_slots(platform)
  end)
  attempt(function() check_copy(platform) end)
  attempt(function() equal('probe sections', probe_sections(platform), PROBE_SECTIONS) end)
  local expected_order = legacy and '1,2' or '2,1'
  local stored, rows, blocks
  attempt(function()
    local entry = storage.v2[platform_index]
    local physical = entry.filters[FREIGHT.id].blocks
    local ids = entry.assignment_order and table.concat(entry.assignment_order, ',') or 'absent'
    stored = ids .. ' / ' .. tostring(physical[1].editor_position) .. ',' .. tostring(physical[2].editor_position)
    if legacy then
      if entry.assignment_order then equal('restored legacy assignment IDs', ids, expected_order) end
      equal('legacy freight block positions', (physical[1].editor_position or 1) .. ',' .. (physical[2].editor_position or 2), expected_order)
    else
      equal('saved assignment display order / positions of physical freight blocks', stored, '2,1 / 2,1')
    end
  end)
  if #problems == 0 then
    local row = open_card(player, platform_index)
    equal('GUI platform name', control(row, 'row_name').caption, PLATFORM_NAME)
    rows = sibling_order.assignments(control(row, 'assignment_' .. platform_index .. '_1'))
    equal('editor order of the two assignment IDs', rows, expected_order)
    equal('selected relay before inspecting either assignment', control(row, 'assignment_name_' .. platform_index .. '_' .. RELAY.id).toggled, true)
    for _, spec in ipairs(ASSIGNMENTS) do
      local seen = check_gui(row, platform_index, spec, expected_order)
      if seen then blocks = seen end
    end
    equal('editor order from the registry matches the visible rows', table.concat(filters.editor_assignments(platform), ','), rows)
  end
  assert(#problems == 0, table.concat(problems, ' | '))
  if close_after then gui.toggle_modal(player) end
  return true, 'saved=' .. stored .. '; editor=' .. rows .. ' / ' .. blocks
end

function fixture.probe(player_index, platform_index)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  local text, places = probe_sections(platform)
  return text, PROBE_SECTIONS, text == PROBE_SECTIONS, places
end

function fixture.unmark(player_index, platform_index)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  local sections = platform.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local marked = section.get_slot(1)
    local value = marked and marked.value
    if section.group == '' and value and value.type == 'virtual' and value.name == FREIGHT_SECTIONS.req.signal then
      local item = section.get_slot(2)
      section.filters = { { value = item.value, min = item.min, request_from = item.request_from, import_from = item.import_from } }
      return true
    end
  end
  error('The request section of the freight was not found before the perturbation', 0)
end

function fixture.deref(player_index, platform_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local entry = assert(storage.v2 and storage.v2[platform_index], 'Missing saved registry')
  local refs = assert(entry.sections[FREIGHT.id], 'Missing saved sections of the freight')
  local stranger = assert(player.force.create_space_platform{
    name = PLATFORM_NAME .. ' stranger', planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
  }, 'Could not create the stranger platform')
  stranger.apply_starter_pack()
  refs.hold = assert(stranger.hub.get_logistic_sections().add_section(), 'Could not add a section of the stranger')
end

function fixture.perturb(player_index, platform_index)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  erase_order(platform)
  local sections = platform.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == '' and slot_text(section.get_slot(1)) == 'virtual:' .. PROBE_SIGNAL .. '/' .. PROBE_NUMBER then
      section.set_slot(1, probe_value(PROBE_WRONG_NUMBER))
      return
    end
  end
  error('The numbered probe section is missing before the perturbation', 0)
end

function fixture.hub_open(player_index, platform_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local hub = player.force.platforms[platform_index].hub
  character = player.character
  if gui.modal_open(player_index) then gui.toggle_modal(player) end
  local before = controller_name(player)
  player.set_controller{ type = defines.controllers.remote, surface = hub.surface, position = hub.position }
  player.opened = hub
  return tostring(player.opened == hub) .. ' from=' .. before .. ' with_character=' .. tostring(character and character.valid or false)
end

function fixture.hub_capture(player_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local opened = player.opened
  return 'opened=' .. (opened and opened.valid and opened.type or 'none') .. ' controller=' .. controller_name(player)
end

function fixture.hub_back(player_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  if not gui.modal_open(player_index) then gui.toggle_modal(player) end
  return tostring(gui.modal_open(player_index))
end

function fixture.hub_close(player_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local returned, failure = pcall(function()
    player.opened = nil
    if character and character.valid then
      player.set_controller{ type = defines.controllers.remote, surface = character.surface, position = character.position }
      player.set_controller{ type = defines.controllers.character, character = character }
    end
  end)
  character = nil
  assert(returned, 'The player was not returned to the character: ' .. tostring(failure))
  return controller_name(player)
end

local function platforms_of(player_index, platform_index, neighbour_index)
  local force = assert(game.get_player(player_index), 'Missing fixture player').force
  return assert(force.platforms[platform_index], 'Missing saved platform: ' .. tostring(platform_index)),
    assert(force.platforms[neighbour_index], 'Missing neighbouring platform: ' .. tostring(neighbour_index))
end

local function upgrade_slot(slot)
  local value = slot and slot.value
  if not value then return '-' end
  if value.type ~= 'virtual' then return value.name .. '/' .. tostring(slot.min) end
  for _, roles in pairs(marker.SIGNALS) do
    for _, signal in pairs(roles) do
      if signal == value.name then return 'virtual:' .. value.name end
    end
  end
  return 'virtual:' .. value.name .. '/' .. tostring(slot.min)
end

local function upgrade_line(section)
  return (section.group == '' and '-' or section.group) .. '/' .. upgrade_slot(section.get_slot(1)) .. '/'
    .. upgrade_slot(section.get_slot(2)) .. '/' .. tostring(section.active)
end

function fixture.upgrade_seed(player_index, platform_index, neighbour_index, keep_flag)
  local platform, neighbour = platforms_of(player_index, platform_index, neighbour_index)
  local index = platform.index
  local members = #platform.force.get_logistic_group(RELAY.group).members
  equal('uses in the save predating group holders', members, 0)
  equal('no holder registry in the older save', storage.group_holders, nil)
  storage.v2[index].group_counts = nil
  erase_order(platform)
  local dressed = legacy_seed.dress(platform)
  local stray = assert(platform.hub.get_logistic_sections().add_section(
    legacy_seed.group_name(index, { id = LOST_ASSIGNMENT, kind = 'transport', name = 'Lost' }, filters.HOLD)),
    'Could not add the section without a registry record')
  stray.set_slot(1, { value = { type = 'item', name = 'copper-plate', quality = 'normal', comparator = '=' }, min = 9 })
  local copy = assert(neighbour.hub.get_logistic_sections().add_section(
    legacy_seed.group_name(index, { id = FREIGHT.id, kind = FREIGHT.kind, name = FREIGHT.name }, filters.HOLD)),
    'Could not add the foreign section')
  copy.active = false
  local lost = assert(neighbour.hub.get_logistic_sections().add_section(), 'Could not add the section without a marker')
  lost.set_slot(1, { value = { type = 'item', name = 'copper-plate', quality = 'normal', comparator = '=' }, min = 5 })
  local renamed = assert(neighbour.hub.get_logistic_sections().add_section(RENAMED_GROUP), 'Could not add the renamed section')
  renamed.set_slot(1, { value = { type = 'item', name = 'stone-brick', quality = 'normal', comparator = '=' }, min = 4 })
  if not keep_flag then
    storage[section_cleanup.DONE] = nil
  end
  local apply_other_hubs = filters.apply
  filters.apply = function(candidate)
    if candidate.index ~= index then return apply_other_hubs(candidate) end
  end
  local _, _, cleaned = fixture.upgrade_state(player_index, platform_index, neighbour_index)
  return 'group uses before upgrade=' .. members .. ' dressed=' .. dressed .. ' cleaned=' .. tostring(cleaned) .. ' pending=' .. tostring(section_cleanup.pending())
    .. ' state=' .. fixture.upgrade_state(player_index, platform_index, neighbour_index)
end

function fixture.upgrade_state(player_index, platform_index, neighbour_index)
  local platform, neighbour = platforms_of(player_index, platform_index, neighbour_index)
  local parts = {}
  for _, hub in ipairs({ platform.hub, neighbour.hub }) do
    local sections = hub.get_logistic_sections()
    for index = 1, sections.sections_count do
      parts[#parts + 1] = upgrade_line(sections.get_section(index))
    end
  end
  local names = {}
  for _, name in pairs(platform.force.get_logistic_groups()) do names[#names + 1] = name end
  table.sort(names)
  parts[#parts + 1] = 'groups=' .. table.concat(names, ',')
  table.sort(parts)
  local text = table.concat(parts, ';')
  return text, UPGRADE_STATE, text == UPGRADE_STATE
end

function fixture.lose_group(player_index, platform_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  assert(player.force.platforms[platform_index], 'Missing saved platform: ' .. tostring(platform_index))
  assert(player.force.get_logistic_group(RELAY.group), 'Missing force logistic group before its deletion: ' .. RELAY.group)
  player.force.delete_logistic_group(RELAY.group)
  return player.force.get_logistic_group(RELAY.group) == nil
end

function fixture.lost_group(player_index, platform_index)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  local saved = filters.list(platform)[RELAY.id]
  local block = only('registry assignment ' .. RELAY.id .. ' blocks', saved.blocks, 1)
  return (block.group or '-') .. '/' .. tostring(block.active) .. '/' .. copy_text(block.items) .. '/' .. copy_text(block.snapshot)
end

function fixture.lost_window(player_index, platform_index)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local row = open_card(player, platform_index)
  local block = '_' .. platform_index .. '_' .. RELAY.id .. '_1'
  local label = control(row, 'v2_block_name' .. block)
  local caption = type(label.caption) == 'table' and tostring(label.caption[1]) or label.caption
  return caption .. '/' .. tostring(control(row, 'v2_block_active' .. block).state)
    .. '/' .. control(row, 'v2_quota' .. block .. '__slot_' .. RELAY.pos).sprite
    .. '/' .. control(row, 'v2_quota' .. block .. '__count_' .. RELAY.pos).caption
end

function fixture.drop_copy(player_index, platform_index)
  local platform = assert(game.get_player(player_index), 'Missing fixture player').force.platforms[platform_index]
  local saved = filters.list(platform)[RELAY.id]
  local block = only('registry assignment ' .. RELAY.id .. ' blocks', saved.blocks, 1)
  local dropped = block.snapshot ~= nil
  block.snapshot = nil
  return dropped
end

return fixture
