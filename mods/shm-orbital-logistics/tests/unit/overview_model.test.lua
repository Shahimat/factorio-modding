local IRON = 'iron-plate'
local ITEM_KEY = 'iron-plate|normal'
local RARE_KEY = 'iron-plate|rare'
local FORCE = 'crew'

local gui = require('gui-engine.init')
local fake = require('gui-engine.tests.unit.support.fake_adapter')
local stubs = require('stubs.factorio')
local model = require('src.gui.model')
local facade = require('src.gui.engine')
local filters = require('prototypes.filters')
local notices = require('prototypes.rejection_notices')
local detail_model = require('src.gui.modal.shared.detail_model')
local Modal = require('src.gui.modal.modal_gui')
local constants = require('src.gui.modal.shared.constants')

local function find(element, name)
  if element.name == name then return element end
  for _, child in ipairs(element.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function planet_logistics(name, index)
  local surface = { valid = true, name = name, index = index }
  local ground = { surface = surface, silos = {}, searches = 0, queries = {}, targets = 0, loads = 0, robots = 0 }
  local networks = 0
  function surface.find_entities_filtered(filter)
    ground.searches = ground.searches + 1
    local found = {}
    for _, silo in ipairs(ground.silos) do
      if (not filter.force or filter.force == silo.force or filter.force == silo.force.name or filter.force == silo.force.index)
        and (not filter.type or filter.type == silo.type) and (not filter.name or filter.name == silo.name) then
        found[#found + 1] = silo
      end
    end
    return found
  end
  function ground.network(force, stock)
    networks = networks + 1
    local network = { valid = true, network_id = networks, force = force, surface = surface, requesters = {},
      get_item_count = function(pair)
        local quality = pair.quality or 'normal'
        local key = pair.name .. '|' .. quality
        ground.queries[#ground.queries + 1] = key
        assert(prototypes.item[pair.name], 'Unknown item passed to get_item_count: ' .. pair.name)
        assert(prototypes.quality[quality], 'Unknown quality passed to get_item_count: ' .. quality)
        return stock[key] or 0
       end }
    force.logistic_networks = force.logistic_networks or {}
    local list = force.logistic_networks[name] or {}
    force.logistic_networks[name] = list
    list[#list + 1] = network
    return network
  end
  function ground.silo(network, automated, enabled)
    local point = { valid = true, enabled = enabled, logistic_network = enabled and network or { valid = false } }
    local order = { cargo = {}, robots = {} }
    setmetatable(point, { __index = function(_, key)
      if key == 'targeted_items_deliver' then
        ground.robots = ground.robots + 1
        return order.robots
      end
    end })
    local silo = { valid = true, active = true, name = 'rocket-silo', type = 'rocket-silo', unit_number = index * 1000 + #ground.silos + 1,
      force = network.force, surface = surface, use_transitional_requests = automated,
      get_inventory = function(kind)
        assert_eq(kind, defines.inventory.rocket_silo_rocket)
        ground.loads = ground.loads + 1
        return { get_contents = function() return order.cargo end }
      end,
      get_logistic_point = function(member)
        assert_eq(member, defines.logistic_member_index.rocket_silo_requester)
        return point
      end }
    setmetatable(silo, { __index = function(_, key)
      if key == 'transitional_request_target' then
        ground.targets = ground.targets + 1
        return order.target
      end
    end })
    ground.silos[#ground.silos + 1] = silo
    if enabled then network.requesters[#network.requesters + 1] = silo end
    return order
  end
  return ground
end

local function scene()
  stubs.install()
  local reads, stocks = {}, {}
  local force = { name = FORCE, index = 2, platforms = {}, recipes = {}, logistic_networks = {}, count_reads = 0 }
  local place = { name = 'nauvis', localised_name = 'Nauvis' }
  local gleba = { name = 'gleba', localised_name = 'Gleba' }
  local ground, neighbour_ground = planet_logistics('nauvis', 1), planet_logistics('gleba', 2)
  force.get_entity_count = function(name)
    force.count_reads = force.count_reads + 1
    local count = 0
    for _, planet in ipairs({ground, neighbour_ground}) do
      for _, silo in ipairs(planet.silos) do
        if silo.valid and silo.name == name and silo.force == force then count = count + 1 end
      end
    end
    return count
  end
  game.planets = {
    nauvis = { name = 'nauvis', valid = true, surface = ground.surface },
    gleba = { name = 'gleba', valid = true, surface = neighbour_ground.surface },
    fulgora = { name = 'fulgora', valid = true, create_surface = function() error('A tooltip must never generate a planet') end },
  }
  game.surfaces = { ground.surface, neighbour_ground.surface, nauvis = ground.surface, gleba = neighbour_ground.surface }
  prototypes = {
    get_entity_filtered = function() return { ['rocket-silo'] = {} } end,
    item = { [IRON] = { name = IRON, localised_name = 'Iron', stack_size = 100 },
      ['copper-plate'] = { name = 'copper-plate', localised_name = 'Copper', stack_size = 100 } },
    quality = { normal = { name = 'normal' }, rare = { name = 'rare' } },
    recipe = {}, space_location = { nauvis = place, gleba = gleba },
  }
  helpers = { table_to_json = function(stops) return table.concat(stops, ',') end }
  defines.logistic_member_index = { space_platform_hub_requester = 1, rocket_silo_requester = 2 }
  defines.inventory.hub_main = 1
  defines.inventory.rocket_silo_rocket = 2
  defines.mouse_button_type = { left = 1, right = 2 }
  settings = { global = { ['shm-orbital-logistics-enabled'] = { value = false } } }
  storage.v2 = {}
  for index = 1, 12 do
    local platform = { index = index, name = 'P' .. index, force = force, valid = true, space_location = index == 1 and place or gleba,
      scheduled_for_deletion = 0 }
    stocks[index] = 10
    platform.can_leave_current_location = function() return not platform.waiting end
    platform.hub = {
      valid = true, type = 'space-platform-hub', force = force, surface = { platform = platform },
      get_inventory = function()
        return { get_contents = function()
          reads[#reads + 1] = index
          return {{ name = IRON, quality = 'normal', count = stocks[index] }}
        end }
      end,
      get_logistic_point = function() return nil end,
    }
    force.platforms[index] = platform
    local items = {{ name = IRON, quality = 'normal', min = 50, pos = 1 }}
    storage.v2[index] = { next_id = 2, filters = {{ id = 1, name = 'Reserve', kind = 'reserve', source = 'planet',
      from = {}, to = {}, items = items, blocks = {{ active = true, items = items }} }} }
  end
  local adapter, host = fake.new(1)
  local _, other_host = fake.new(2)
  local players = {{ index = 1, force = force, gui = { screen = host } }, { index = 2, force = force, gui = { screen = other_host } }}
  game.forces, game.connected_players = { [FORCE] = force, player = { name = 'player', index = 1, platforms = {} } }, players
  game.get_player = function(index) return players[index] end
  local data = model.create()
  local state = gui.create_state()
  storage.gui_engine, storage.model = state, data
  local engine
  local function attach()
    local create = gui.new
    gui.new = function(records, saved)
      engine = create(records, saved, adapter)
      return engine
    end
    facade.on_load()
    gui.new = create
  end
  attach()
  local function open(index)
    model.refresh_force(FORCE, players[index])
    return engine:mount(index == 1 and host or other_host, Modal.name, {
      key = constants.ROOT_KEY .. index, props = { force_name = FORCE, width = 1100, height = 800 },
    })
  end
  local function tick()
    game.tick = game.tick + 60
    if not model.refresh_all() then engine:refresh() end
  end
  return { engine = engine, data = data, state = state, adapter = adapter, host = host, other_host = other_host,
    force = force, ground = ground, neighbour_ground = neighbour_ground,
    reads = reads, stocks = stocks, open = open, tick = tick, attach = attach }
end

local function toggle(s, host, index)
  local row = assert(find(host, 'shm_ol_row_' .. index))
  assert_true(s.engine:dispatch('on_gui_click', { element = assert(find(row, 'shm_ol_row_toggle')), player_index = host.player_index }))
end

local function renders(state, component)
  local count = 0
  for _, record in pairs(state.instances) do
    if not component or record.type == component then count = count + record.renders end
  end
  return count
end

local function balance(s, key)
  return s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].live[key]
end

local function text_writes(element)
  local stored, count = { text = element.text }, 0
  rawset(element, 'text', nil)
  setmetatable(element, {
    __index = stored,
    __newindex = function(_, key, item)
      if key == 'text' then count = count + 1 end
      stored[key] = item
    end,
  })
  return function() return count end
end

describe('reactive platform overview', function()
  it('removes just the timed refusal on both open cards at its original deadline after reopening', function()
    local s = scene()
    local platform = s.force.platforms[1]
    local records = storage.v2[1].filters
    records[1].items[2] = { name = 'copper-plate', min = 10, pos = 2 }
    local items = {{ name = 'copper-plate', min = 5, pos = 1 }}
    records[2] = { id = 2, name = 'Depot', kind = 'depot', supply = 'platform', from = {}, to = {},
      items = items, blocks = {{ items = items }} }
    filters.resync(platform)
    records[2].broken = { hold = true }
    storage.v2_notices = { [FORCE] = { [1] = { [2] = { item = ITEM_KEY, other = 1, tick = 0 } } } }
    local first = s.open(1)
    s.open(2)
    for _, host in ipairs({ s.host, s.other_host }) do
      toggle(s, host, 1)
      assert_true(facade.dispatch('on_gui_click', {
        player_index = host.player_index, element = find(host, 'shm_ol_assignment_name_1_2'),
      }))
    end
    local rejected = 'shm_ol_assignment_notice_rejected-iron-plate|normal'
    local persistent = 'shm_ol_assignment_notice'
    local status = find(s.other_host, 'shm_ol_assignment_status')
    local duplicate = find(s.other_host, persistent)
    local broken = find(s.other_host, 'shm_ol_assignment_warning')
    local legacy = find(s.other_host, rejected)
    assert_eq(legacy.caption, { '', { 'shm-orbital-logistics.warning-rejected', '[item=iron-plate]', 'Reserve' } })
    assert_eq(duplicate.caption[2][1], 'shm-orbital-logistics.warning-duplicate')
    assert_eq(duplicate.caption[4][2][1], 'shm-orbital-logistics.pane-kind')
    game.tick = 57
    local picker = find(s.host, 'shm_ol_v2_quota_1_2_1__slot_2_0')
    picker.elem_value = { name = IRON, quality = 'normal' }
    assert_true(facade.dispatch('on_gui_elem_changed', { player_index = 1, element = picker }))
    assert_eq(find(s.other_host, rejected).caption[2][1], 'shm-orbital-logistics.warning-rejected')
    assert_eq(find(s.other_host, rejected).caption[4][2][1], 'shm-orbital-logistics.pane-kind')
    assert_nil(facade.popup_element(1))
    s.engine:close(first)
    game.tick = 1001
    s.open(1)
    assert_eq(find(s.host, rejected).caption[2][3], 'Reserve')
    game.tick = 1856
    notices.expire(game.tick, model.refresh_watched)
    assert_true(find(s.host, rejected) ~= nil and find(s.other_host, rejected) ~= nil)
    local before = #s.reads
    game.tick = 1857
    notices.expire(game.tick, model.refresh_watched)
    assert_eq({ #s.reads - before, s.reads[#s.reads] }, { 1, 1 })
    assert_nil(find(s.host, rejected))
    assert_nil(find(s.other_host, rejected))
    assert_true(find(s.other_host, persistent) == duplicate)
    assert_true(broken ~= nil and find(s.other_host, 'shm_ol_assignment_warning') == broken)
    assert_true(status ~= nil and find(s.other_host, 'shm_ol_assignment_status') == status)
  end)

  it('restores a returning player’s open cards immediately, without touching a peer’s hub or the native picker', function()
    local s = scene()
    local platform = s.force.platforms[1]
    local player, peer = game.get_player(1), game.get_player(2)
    defines.gui_type = { none = 'none', custom = 'custom' }
    assert_eq(filters.set(platform, { id = 2, kind = 'depot', name = 'Depot', items = {{ name = 'copper-plate', min = 5 }} }), 2)
    game.tick = 5
    notices.set(platform, 1, 'copper-plate|normal', 2, 'kind')
    s.open(1)
    toggle(s, s.host, 1)
    s.open(2)
    toggle(s, s.other_host, 2)
    local name = 'shm_ol_assignment_notice'
    assert_eq(find(s.host, name).caption[2][1], 'shm-orbital-logistics.warning-rejected')
    facade.open_group(player, { player = 1, platform = 1, assignment = 1, block = 1, name = '', groups = { 'Ore' } })
    local group = facade.popup_element(1)
    local field = find(group, 'shm_ol_group_name')
    group.shm_ol_group_name = field
    field.text = '[item=iron-plate] Draft'
    local picker = { valid = true }
    player.opened, player.opened_gui_type = picker, defines.gui_type.custom
    local function leave()
      game.connected_players = { peer }
      facade.on_player_left_game({ player_index = 1 })
    end
    local function join(tick)
      game.tick = tick
      game.connected_players = { player, peer }
      local reads = #s.reads
      facade.on_player_joined_game({ player_index = 1 })
      assert_eq({ #s.reads - reads, s.reads[#s.reads] }, { 1, 1 })
      assert_true(player.opened == picker and facade.popup_element(1) == group)
      assert_true(find(group, 'shm_ol_group_name') == field and field.icon_selector)
      assert_eq(field.text, '[item=iron-plate] Draft')
    end
    leave()
    join(1804)
    assert_true(find(s.host, name) ~= nil, 'Joining before the deadline retains the notice')
    leave()
    game.tick = 1805
    local before = #s.reads
    notices.expire(game.tick, model.refresh_watched)
    assert_eq(#s.reads, before, 'There is no observer for this hub')
    assert_nil(notices.get(platform, 1))
    assert_true(find(s.host, name) ~= nil, 'The disconnected GUI still contains the saved label')
    join(1810)
    assert_nil(find(s.host, name))
    assert_true(find(s.host, 'shm_ol_assignment_status') ~= nil)
  end)

  it('removes an expired saved refusal on the first writable solo tick without a join or a regular refresh', function()
    local s = scene()
    local platform = s.force.platforms[1]
    assert_eq(filters.set(platform, { id = 2, kind = 'depot', name = 'Depot', items = {{ name = 'copper-plate', min = 5 }} }), 2)
    game.tick = 5
    notices.set(platform, 1, 'copper-plate|normal', 2, 'kind')
    s.open(1)
    toggle(s, s.host, 1)
    local label = assert(find(s.host, 'shm_ol_assignment_notice'))
    local player = game.get_player(1)
    game.players, game.connected_players = { player }, {}
    game.is_multiplayer = function() return false end
    local saved_game = game
    local fresh = assert(loadfile(assert(package.searchpath('src.gui.engine', package.path))))()
    local new = gui.new
    gui.new = function(state, data) return new(state, data, s.adapter) end
    game = nil
    local ok, err = pcall(fresh.on_load)
    gui.new, game = new, saved_game
    assert(ok, err)
    assert_true(label.valid)
    game.tick = 1810
    fresh.on_tick()
    assert_false(label.valid)
    assert_true(fresh.modal_open(1))
    local reads = #s.reads
    game.tick = 1811
    fresh.on_tick()
    assert_eq(#s.reads, reads, 'Restoring an open card is not a new periodic task')
  end)

  it('identifies the remote hub and assignment on a rejected group edit even when the local assignment has the same ID', function()
    local s = scene()
    local origin, target = s.force.platforms[1], s.force.platforms[2]
    local group = { filters = {} }
    s.force.get_logistic_groups = function() return { 'Ore' } end
    s.force.get_logistic_group = function(name) if name == 'Ore' then return group end end
    assert_eq(filters.set(origin, { id = 1, name = 'Local reserve', kind = 'reserve', blocks = {{ group = 'Ore' }} }), 1)
    assert_eq(filters.patch(target, 1, { name = 'Freight reserve' }), 1)
    assert_eq(filters.set(target, { id = 2, kind = 'depot', blocks = {{ group = 'Ore' }} }), 2)
    s.open(1)
    toggle(s, s.host, 1)
    local picker = find(s.host, 'shm_ol_v2_quota_1_1_1__slot_1_0')
    picker.elem_value = { name = IRON, quality = 'normal' }
    assert_true(facade.dispatch('on_gui_elem_changed', { player_index = 1, element = picker }))
    local label = assert(find(s.host, 'shm_ol_assignment_notice'))
    assert_eq(label.caption[2][3], 'Freight reserve')
    assert_eq(label.caption[6], { '', { 'entity-name.space-platform-hub' }, { 'colon' }, ' ', 'P2' })
    assert_nil(facade.popup_element(1))
    target.name = 'Second ship'
    assert_eq(filters.patch(target, 1, { name = '' }), 1)
    s.tick()
    assert_true(find(s.host, 'shm_ol_assignment_notice') == label)
    assert_eq(label.caption[2][3], { 'shm-orbital-logistics.assignment-unnamed', 1 })
    assert_eq(label.caption[6][5], 'Second ship')
  end)

  it('edits each shared slot minimum separately and shows one hub stock and shipment against the combined target', function()
    local s = scene()
    storage.v2[1].filters[1].items[1].min = 60
    s.stocks[1] = 70
    s.open(1)
    toggle(s, s.host, 1)
    local function click(name)
      assert_true(facade.dispatch('on_gui_click', { player_index = 1, element = assert(find(s.host, name)) }))
    end
    local function pick_and_set(slot, minimum)
      local picker = assert(find(s.host, slot .. '_0'))
      picker.elem_value = { name = IRON, quality = 'normal' }
      assert_true(facade.dispatch('on_gui_elem_changed', { player_index = 1, element = picker }))
      local field = assert(find(s.host, 'shm_ol_amount_value'))
      assert_eq(field.text, '0')
      field.text = tostring(minimum)
      assert_true(facade.dispatch('on_gui_text_changed', { player_index = 1, element = field }))
      assert_true(facade.confirm_amount(1))
      assert_nil(find(s.host, 'shm_ol_assignment_notice'))
    end
    click('shm_ol_v2_group_add_1_1')
    local second_block = 'shm_ol_v2_quota_1_1_2'
    pick_and_set(second_block .. '__slot_4', 40)
    local shared = balance(s, ITEM_KEY).shared
    assert_eq(shared.tooltip, { 'shm-orbital-logistics.board-shared-target', 100, { '', 'Reserve', ' — ', 100, '\n' } })
    click('shm_ol_assignment_add_1')
    pick_and_set('shm_ol_v2_quota_1_2_1__slot_2', 20)
    assert_eq(find(s.host, 'shm_ol_v2_quota_1_2_1__count_2').caption, '20')
    assert_eq(find(s.host, 'shm_ol_v2_quota_1_2_1__slot_2').style.name, 'red_slot_button')
    click('shm_ol_assignment_name_1_1')
    assert_eq(find(s.host, 'shm_ol_v2_quota_1_1_1__count_1').caption, '60')
    assert_eq(find(s.host, second_block .. '__count_4').caption, '40')
    click(second_block .. '__slot_4')
    assert_eq(find(s.host, 'shm_ol_amount_value').text, '40')
    facade.close_amount(1)
    local slot = find(s.host, second_block .. '__slot_4')
    assert_eq(slot.style.name, 'red_slot_button')
    local platform = s.force.platforms[1]
    platform.hub.get_logistic_point = function()
      return { targeted_items_deliver = {{ name = IRON, count = 17 }} }
    end
    s.tick()
    local rows = s.data.forces[FORCE].rows[1].detail.assignments
    for _, row in pairs(rows) do
      local live = row.blocks[1].live[ITEM_KEY]
      assert_eq({ live.stored, live.incoming, live.shared.total, row.incoming }, { 70, 17, 120, 17 })
    end
    assert_eq(slot.style.name, 'yellow_slot_button')
    assert_eq(find(s.host, 'shm_ol_assignment_status').caption[6], { 'shm-orbital-logistics.state-hub-incoming', 17 })
    assert_true(filters.patch(platform, 2, { name = 'Outer reserve' }) ~= false)
    s.tick()
    assert_eq(balance(s, ITEM_KEY).shared.tooltip[3], { '',
      { '', 'Reserve', ' — ', 100, '\n' }, { '', 'Outer reserve', ' — ', 20, '\n' },
    })
  end)

  it('keeps every contributor in a bounded LocalisedString and reuses the breakdown across ticks and reorder', function()
    local s = scene()
    local platform, records = s.force.platforms[1], storage.v2[1].filters
    local expected = {}
    for id = 1, 45 do
      local items = {{ name = IRON, min = id, pos = 1 }}
      local name = id == 10 and '' or 'Reserve ' .. id
      records[id] = { id = id, name = name, kind = 'reserve', from = {}, to = {}, source = 'planet',
        items = items, blocks = {{ items = items }} }
      expected[id] = { name ~= '' and name or { 'shm-orbital-logistics.assignment-unnamed', id }, id }
    end
    filters.resync(platform)
    local function view()
      local snap = { contents = {}, incoming = {} }
      return detail_model.build(platform, snap).assignments[1].blocks[1].live[ITEM_KEY].shared
    end
    local initial = view()
    assert_true(filters.assignment_move(platform, 45, 1))
    game.tick = 60
    assert_true(view() == initial, 'Changing only display order must not rebuild the contributors')
    local found = {}
    local function inspect(text, depth)
      if type(text) ~= 'table' then return end
      assert_true(#text - 1 <= 20 and depth <= 20, 'Factorio LocalisedString limits exceeded')
      if text[3] == ' — ' then found[#found + 1] = { text[2], text[4] } end
      for i = 2, #text do inspect(text[i], depth + 1) end
    end
    s.open(1)
    toggle(s, s.host, 1)
    inspect(find(s.host, 'shm_ol_v2_quota_1_45_1__slot_1').tooltip, 1)
    assert_eq(found, expected)
    assert_eq(initial.total, 1035)
  end)

  it('publishes the ninth linked hub’s slot and its contributions together when its update is applied', function()
    local s = scene()
    local group = { filters = { { value = { name = IRON }, min = 40 } } }
    s.force.get_logistic_groups = function() return { 'Ore' } end
    s.force.get_logistic_group = function(name) if name == 'Ore' then return group end end
    for i = 1, 9 do
      local p = s.force.platforms[i]
      assert_eq(filters.set(p, { id = 1, kind = 'reserve', name = 'A', blocks = {
        { items = {{ name = IRON, min = 60 }} }, { group = 'Ore' }, { group = 'Ore', active = false },
      } }), 1)
      assert_eq(filters.set(p, { id = 2, kind = 'reserve', name = 'B', items = {{ name = IRON, min = 20 }} }), 2)
    end
    group.filters[1].min = 50
    assert_true(filters.on_group_changed({ section = { valid = true, group = 'Ore', owner = s.force.platforms[1].hub } }))
    filters.flush_group_updates()
    local pending = assert(filters.pending_group_updates())
    local last = assert(next(pending))
    assert_nil(next(pending, last))
    local ready = last == 1 and 2 or 1
    s.open(1)
    toggle(s, s.host, last)
    s.open(2)
    toggle(s, s.other_host, ready)
    local function expect_card(host, index, linked_min)
      local board = 'shm_ol_v2_quota_' .. index .. '_1_'
      assert_eq(find(host, board .. '1__count_1').caption, '60')
      assert_eq(find(host, board .. '2__count_1').caption, tostring(linked_min))
      assert_eq(find(host, board .. '3__count_1').caption, '50', 'The disabled block still follows the actual group')
      local shared = s.data.forces[FORCE].rows[index].detail.assignments[1].blocks[2].live[ITEM_KEY].shared
      assert_eq(shared.tooltip, { 'shm-orbital-logistics.board-shared-target', 80 + linked_min, { '',
        { '', 'A', ' — ', 60 + linked_min, '\n' }, { '', 'B', ' — ', 20, '\n' },
      } })
    end
    s.tick()
    expect_card(s.host, last, 40)
    expect_card(s.other_host, ready, 50)
    assert_eq(filters.block(pending[last], 1, 2).snapshot[1].min, 40, 'Rendering must not overwrite the applied snapshot')
    local before = #s.reads
    local hook = filters.recovered_hook
    filters.recovered_hook = facade.groups_recovered
    local ok, err = pcall(filters.flush_group_updates)
    filters.recovered_hook = hook
    assert(ok, err)
    assert_nil(filters.pending_group_updates())
    expect_card(s.host, last, 50)
    assert_eq({ #s.reads - before, s.reads[#s.reads] }, { 1, last }, 'Only the last hub’s open card is republished')
  end)

  it('skips snapshots for all twelve collapsed cards and updates the same expanded slot for hub and planet changes', function()
    local s = scene()
    local stock = { [ITEM_KEY] = 0 }
    s.ground.silo(s.ground.network(s.force, stock), true, true)
    s.neighbour_ground.silo(s.neighbour_ground.network(s.force, { [ITEM_KEY] = 555 }), true, true)
    s.tick()
    s.open(1)
    local before, created = renders(s.state), s.adapter.creates
    s.stocks[1] = 25
    stock[ITEM_KEY] = 61
    s.tick()
    assert_eq(s.reads, {})
    assert_eq({ s.ground.searches, #s.ground.queries, s.neighbour_ground.searches, #s.neighbour_ground.queries }, { 0, 0, 0, 0 })
    assert_eq(s.force.count_reads, 0)
    assert_eq(renders(s.state), before)
    assert_eq(s.adapter.creates, created)

    toggle(s, s.host, 1)
    assert_eq(s.reads, { 1 })
    local name = 'shm_ol_v2_quota_1_1_1__slot_1'
    local slot = assert(find(s.host, name))
    local neighbour = assert(find(s.host, 'shm_ol_row_2'))
    local row_renders = renders(s.state, 'PlatformRow')
    local list_renders = renders(s.state, 'PlatformList')
    assert_eq({ balance(s, ITEM_KEY).stored, balance(s, ITEM_KEY).on_planet }, { 25, 61 })
    s.stocks[1] = 31
    s.tick()
    assert_eq(s.reads, { 1, 1 })
    assert_eq(balance(s, ITEM_KEY).stored, 31)
    stock[ITEM_KEY] = 12300
    s.tick()
    assert_eq({ balance(s, ITEM_KEY).stored, balance(s, ITEM_KEY).on_planet }, { 31, 12300 })
    local text = {}
    for _, part in ipairs(slot.tooltip) do
      if type(part) == 'string' then text[#text + 1] = part end
    end
    assert_true(table.concat(text):find(' 12.3k\n', 1, true) ~= nil, 'Only the planetary stock changed on this slot')
    assert_true(#s.ground.queries > 0, 'The expanded card read the logistic network on Nauvis')
    assert_true(find(s.host, name) == slot)
    assert_true(find(s.host, 'shm_ol_row_2') == neighbour)
    assert_eq(renders(s.state, 'PlatformRow'), row_renders)
    assert_eq(renders(s.state, 'PlatformList'), list_renders)
    local other = game.forces[FORCE].platforms[2]
    other.name = 'Second platform'
    model.on_platform_changed_state({ platform = other })
    assert_eq(s.reads, { 1, 1, 1 })
    assert_eq({ s.neighbour_ground.searches, #s.neighbour_ground.queries }, { 0, 0 }, 'The eleven collapsed cards over Gleba did no stock lookup')
    assert_eq(find(neighbour, 'shm_ol_row_name').caption, 'Second platform')
  end)

  it('opens the selected board without querying removed item or quality prototypes from another saved assignment', function()
    local s = scene()
    s.ground.silo(s.ground.network(s.force, { [ITEM_KEY] = 14 }), true, true)
    storage.v2[1].filters[1].items[1].quality = nil
    local stale = { { name = 'removed-item', quality = 'normal', pos = 1 }, { name = IRON, quality = 'removed-quality', pos = 2 } }
    storage.v2[1].filters[2] = { id = 2, name = 'Old stock', kind = 'reserve', source = 'planet', from = {}, to = {},
      items = stale, blocks = { { active = true, items = stale } } }
    s.open(1)
    toggle(s, s.host, 1)
    assert_eq(find(s.host, 'shm_ol_v2_quota_1_1_1__slot_1').sprite, 'item/iron-plate')
    assert_nil(find(s.host, 'shm_ol_v2_quota_1_2_1'))
    assert_eq(balance(s, ITEM_KEY).on_planet, 14)
    assert_eq(s.ground.queries, { ITEM_KEY })
  end)

  it('uses the largest nonnegative balance per quality across eligible silo networks on the platform force', function()
    local s = scene()
    local a = { [ITEM_KEY] = 14, [RARE_KEY] = 63 }
    local b = { [ITEM_KEY] = 31, [RARE_KEY] = 9 }
    local first = s.ground.network(s.force, a)
    s.ground.silo(first, true, true)
    s.ground.silo(s.ground.network(s.force, b), true, true)
    s.ground.silo(first, true, true)
    local decoy = { [ITEM_KEY] = 999, [RARE_KEY] = 888 }
    s.ground.silo(s.ground.network(s.force, decoy), false, true)
    s.ground.silo(s.ground.network(s.force, decoy), true, false)
    s.ground.silo(s.ground.network(game.forces.player, decoy), true, true)
    table.insert(storage.v2[1].filters[1].items, { name = IRON, quality = 'rare', pos = 2, min = 50 })
    s.open(1)
    toggle(s, s.host, 1)
    assert_eq({ balance(s, ITEM_KEY).on_planet, balance(s, RARE_KEY).on_planet }, { 31, 63 })
    assert_eq(#s.ground.queries, 4, 'Each of the two networks is read once per quality, even with two silos on the first network')
    a[ITEM_KEY], b[ITEM_KEY] = -9, -3
    s.tick()
    assert_eq({ balance(s, ITEM_KEY).on_planet, balance(s, RARE_KEY).on_planet }, { 0, 63 })
    s.ground.silos = {}
    s.tick()
    assert_eq({ balance(s, ITEM_KEY).on_planet, balance(s, RARE_KEY).on_planet }, { 0, 0 })
  end)

  it('skips the planetary lookup for an expanded platform without any assignment to display', function()
    local s = scene()
    storage.v2[1] = nil
    s.force.platforms[1].waiting = true
    s.open(1)
    toggle(s, s.host, 1)
    s.tick()
    assert_eq({ s.ground.searches, #s.reads }, {0, 0})
    assert_eq(s.data.forces[FORCE].rows[1].detail.list, {})
  end)

  it('shares one survey across open cards, follows addressed cargo by quality through cancellation, launch and landing', function()
    local s = scene()
    local a, b = s.force.platforms[1], s.force.platforms[2]
    b.space_location = a.space_location
    storage.v2[1].filters[1].source = 'platforms'
    for _, index in ipairs({1, 2}) do
      table.insert(storage.v2[index].filters[1].items, { name = IRON, quality = 'rare', pos = 2, min = 5 })
    end
    local net = s.ground.network(s.force, {})
    local first, second, third = s.ground.silo(net, true, true), s.ground.silo(net, true, true), s.ground.silo(net, true, true)
    s.ground.silo(net, true, true)
    local function plates(n, quality) return {{ name = IRON, quality = quality or 'normal', count = n }} end
    local shipments = plates(23)
    a.hub.get_logistic_point = function() return { targeted_items_deliver = shipments } end
    s.open(1)
    toggle(s, s.host, 1)
    local slot = assert(find(s.host, 'shm_ol_v2_quota_1_1_1__slot_1'))
    assert_eq(s.force.count_reads, 0, 'Platform-only intake without a planet delivery does not look for silos')
    toggle(s, s.host, 2)
    a.waiting, b.waiting = true, true
    first.target, first.cargo, first.robots = a, plates(7), plates(7)
    second.target, second.robots = a, plates(7)
    third.target, third.cargo = b, plates(11, 'rare')
    local count_reads = s.force.count_reads
    s.tick()
    local function row(index) return s.data.forces[FORCE].rows[index].detail.assignments[1] end
    assert_eq({ s.force.count_reads - count_reads, s.ground.searches, s.ground.targets, s.ground.loads, s.ground.robots }, {1, 0, 4, 3, 3})
    assert_eq({ row(1).incoming, balance(s, ITEM_KEY).incoming, balance(s, RARE_KEY).incoming }, {44, 44, 0})
    assert_eq({ row(2).blocks[1].live[ITEM_KEY].incoming, row(2).blocks[1].live[RARE_KEY].incoming }, {0, 11})
    assert_true(slot == find(s.host, 'shm_ol_v2_quota_1_1_1__slot_1'))
    assert_eq(slot.style.name, 'yellow_slot_button')
    first.target = nil
    s.tick()
    assert_eq(row(1).incoming, 30, 'Cancelling the first order excludes its cargo still in the silo')
    second.target, shipments = nil, plates(30)
    s.tick()
    assert_eq(row(1).incoming, 30, 'A launch is counted once at the hub')
    a.waiting, shipments, s.stocks[1] = false, {}, 40
    s.tick()
    assert_eq({ row(1).incoming, balance(s, ITEM_KEY).stored, slot.style.name }, {0, 40, 'red_slot_button'})
  end)

  it('distinguishes a known empty planet without a surface from an inapplicable orbit, source or block', function()
    local s = scene()
    local platform, filter = s.force.platforms[1], storage.v2[1].filters[1]
    s.ground.silo(s.ground.network(s.force, { [ITEM_KEY] = 14 }), true, true)
    s.open(1)
    toggle(s, s.host, 1)
    local function check(expected, reason)
      s.tick()
      assert_eq(balance(s, ITEM_KEY).on_planet, expected, reason)
    end
    filter.source = 'any'
    check(14, 'Both sources allow the current planet')
    filter.blocks[1].active = false
    check(nil, 'Disabling only the block hides the planetary stock')
    filter.blocks[1].active = true
    filter.source = 'platforms'
    check(nil, 'Platform-only intake excludes the planet')
    filter.source, filter.from = 'planet', { gleba = true }
    check(nil, 'Nauvis is outside this assignment’s intake orbits')
    filter.from = {}
    platform.space_location = { name = 'fulgora' }
    check(0, 'A planet without a generated surface has zero stock')
    platform.space_location = { name = 'solar-system-edge' }
    check(nil, 'The orbit has no corresponding planet')
    platform.space_location = nil
    check(nil, 'There is no planet in flight')
  end)

  it('reads a shared visible detail once per tick and preserves each player’s expansion across closing', function()
    local s = scene()
    local first = s.open(1)
    local second = s.open(2)
    toggle(s, s.host, 1)
    assert_nil(find(s.other_host, 'shm_ol_row_detail'))
    toggle(s, s.other_host, 1)
    s.tick()
    assert_eq(s.reads, { 1, 1, 1 })
    s.engine:close(first)
    s.tick()
    assert_eq(#s.reads, 4)
    s.engine:close(second)
    s.tick()
    assert_eq(#s.reads, 4)
    s.stocks[1] = 42
    s.open(1)
    assert_eq(#s.reads, 5)
    assert_eq(s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].live[ITEM_KEY].stored, 42)
    toggle(s, s.host, 1)
    s.tick()
    assert_eq(#s.reads, 5)
  end)

  it('highlights a newly filled slot at the end of dispatch, keeps the typed amount text and confirms the same popup after reattaching', function()
    local s = scene()
    s.open(1)
    toggle(s, s.host, 1)
    local prefix = 'shm_ol_v2_quota_1_1_1__slot_'
    local picker = assert(find(s.host, prefix .. '2_0'))
    local neighbour = assert(find(s.host, prefix .. '3_0'))
    picker.elem_value = { name = 'copper-plate', quality = 'normal' }
    assert_true(facade.dispatch('on_gui_elem_changed', { player_index = 1, element = picker }))
    local slot = assert(find(s.host, prefix .. '2'))
    assert_true(slot.toggled)
    assert_true(neighbour.valid)
    local field = assert(find(s.host, 'shm_ol_amount_value'))
    local writes = text_writes(field)
    field.text = '17'
    local typed = writes()
    assert_true(facade.dispatch('on_gui_text_changed', { player_index = 1, element = field }))
    assert_eq(writes(), typed, 'typing must not rewrite the amount field: a script write moves the caret to the end')
    s.attach()
    assert_true(facade.popup_element(1) == find(s.host, 'shm_ol_amount'))
    assert_true(facade.confirm_amount(1))
    assert_nil(facade.popup_element(1))
    assert_false(slot.toggled)
    assert_eq(s.data.forces[FORCE].rows[1].detail.assignments[1].blocks[1].items[2].min, 17)
  end)
end)

model.attach(nil, nil)
prototypes, helpers, settings = nil, nil, nil
stubs.remove()
