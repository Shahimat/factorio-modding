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
local ASSIGNMENTS = { FREIGHT, RELAY }
local EDIT_EVENTS = { text = 'on_gui_text_changed', elem_value = 'on_gui_elem_changed', state = 'on_gui_checked_state_changed' }
local LEGACY_PANEL = 'shm_ol_panel'
local LEGACY_LINES = 'shm_ol_lines'
local SAVE_PROBE = 'shm_ol_save_probe'
local filters = require('prototypes.filters')
local gui = require('src.gui.engine')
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
  end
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

function fixture.setup(player_index)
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
  local row = open_card(player, platform.index)
  for _, spec in ipairs(ASSIGNMENTS) do configure(player, row, platform.index, spec) end
  return platform.index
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
    local block = only(label .. ' blocks', saved.blocks, 1)
    equal(label .. ' block active', block.active, spec.active)
    equal(label .. ' block group', block.group, spec.group)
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

local function check_logistic_slots(platform)
  local group = assert(platform.force.get_logistic_group(RELAY.group), 'Missing force logistic group: ' .. RELAY.group)
  local stock = only(RELAY.group .. ' filters', group.filters, RELAY.pos)
  check_item(RELAY.group, stock.value, stock.min, RELAY, RELAY.min)

  local prefix = '⚙ Orbital Logistics — v2 p' .. platform.index .. ' f1 transport '
  local expected = {
    [prefix .. 'req_nauvis · ' .. FREIGHT.name] = FREIGHT.min,
    [prefix .. 'hold · ' .. FREIGHT.name] = 0,
  }
  local sections = platform.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local name = section.group
    if filters.is_service(name) then
      local minimum = assert(expected[name], 'Unexpected hub section: ' .. name)
      local request = minimum > 0
      local slot = only(name .. ' filters', section.filters, 1)
      check_item(name, slot.value, slot.min, FREIGHT, minimum)
      equal(name .. ' request source', slot.request_from or 'planet', request and 'planet' or 'all')
      equal(name .. ' import planet', slot.import_from and slot.import_from.name, request and FREIGHT.from or nil)
      equal(name .. ' active', section.active, request)
      expected[name] = nil
    end
  end
  local missing = next(expected)
  assert(not missing, 'Missing hub section: ' .. tostring(missing))
end

local function check_picker(row, name, planet)
  local children = control(row, name).children
  equal(name .. ' picker slot count', #children, 2)
  equal(name .. ' planet slot', children[1].type, 'sprite-button')
  equal(name .. ' planet sprite', children[1].sprite, 'space-location/' .. planet)
  equal(name .. ' free slot', children[2].type, 'choose-elem-button')
end

local function check_gui(row, index, spec)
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
  equal(name .. ' block enabled', control(row, 'v2_block_active' .. block).state, spec.active)
  if spec.group then equal(name .. ' group caption', control(row, 'v2_block_name' .. block).caption, spec.group) end
  local board = 'v2_quota' .. block
  local slot = control(row, board .. '__slot_' .. spec.pos)
  equal(name .. ' board sprite', slot.sprite, 'item/' .. spec.item)
  equal(name .. ' board quality', slot.quality and slot.quality.name, spec.quality)
  equal(name .. ' board slot enabled', slot.enabled, spec.active)
  equal(name .. ' board minimum', control(row, board .. '__count_' .. spec.pos).caption, tostring(spec.min))
  local status = control(row, 'assignment_status').caption
  equal(name .. ' status', status[4] and status[4][1], 'shm-orbital-logistics.' .. spec.status)
end

function fixture.check(player_index, platform_index, close_after)
  local player = assert(game.get_player(player_index), 'Missing fixture player')
  local platform = player.force.platforms[platform_index]
  assert(platform and platform.valid and platform.hub and platform.hub.valid, 'Missing saved platform or hub: ' .. tostring(platform_index))
  equal('saved platform name', platform.name, PLATFORM_NAME)
  check_registry(platform)
  check_logistic_slots(platform)
  local row = open_card(player, platform_index)
  equal('GUI platform name', control(row, 'row_name').caption, PLATFORM_NAME)
  for _, spec in ipairs(ASSIGNMENTS) do check_gui(row, platform_index, spec) end
  if close_after then gui.toggle_modal(player) end
  return true
end

return fixture
