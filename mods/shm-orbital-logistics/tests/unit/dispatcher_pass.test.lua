local stubs = require('stubs.factorio')

local handle = stubs.install()
defines.inventory.hub_main = 2
defines.inventory.cargo_unit = 3
defines.logistic_member_index = { space_platform_hub_requester = 1, rocket_silo_requester = 2 }
defines.inventory.rocket_silo_rocket = 4
defines.inventory.cargo_landing_pad_main = 5
defines.logistic_member_index.cargo_landing_pad_requester = 3
defines.cargo_destination = { station = 'station' }
local MANY = { 'battery', 'coal', 'copper-plate', 'iron-plate', 'plastic-bar', 'steel-plate', 'stone-brick' }
local stack_sizes = {}
for _, name in ipairs(MANY) do stack_sizes[name] = { stack_size = 100 } end
prototypes = { item = stack_sizes, space_location = {} }

local IRON = 'iron-plate'
local created = {}
local unit = 0
local filters = require('prototypes.filters')
local dispatcher = require('prototypes.dispatcher')
local pods = require('prototypes.pods')

local function stack(name, count)
  return { name = name, quality = { name = 'normal' }, count = count, prototype = { stack_size = 100 },
    valid_for_read = count > 0 }
end

local function hub_inventory(counts)
  local inv = {}
  for name, count in pairs(counts) do
    local left = count
    while left > 0 do
      local size = math.min(left, 100)
      inv[#inv + 1] = stack(name, size)
      left = left - size
    end
  end
  inv.get_contents = function()
    local out = {}
    for index = 1, #inv do
      local entry = inv[index]
      if entry.valid_for_read then
        out[#out + 1] = { name = entry.name, quality = 'normal', count = entry.count }
      end
    end
    return out
  end
  inv.get_item_count = function(filter)
    local total = 0
    for index = 1, #inv do
      local entry = inv[index]
      if entry.valid_for_read and entry.name == filter.name and entry.quality.name == filter.quality then
        total = total + entry.count
      end
    end
    return total
  end
  inv.count_empty_stacks = function() return 100 end
  inv.supports_bar = function() return false end
  inv.is_filtered = function() return false end
  inv.get_insertable_count = function(pair)
    local room = 100 * inv.count_empty_stacks()
    for _, slot in ipairs(inv) do
      if slot.valid_for_read and slot.name == pair.name and slot.quality.name == pair.quality then room = room + 100 - slot.count end
    end
    return room
  end
  inv.is_empty = function() return #inv == 0 end
  return inv
end

local function cargo_inventory()
  local cargo = {}
  for index = 1, 4 do
    local slot = { count = 0 }
    slot.transfer_stack = function(from, amount)
      local take = math.min(amount, from.count, 100 - slot.count)
      from.count = from.count - take
      if from.count <= 0 then from.valid_for_read = false end
      slot.count = slot.count + take
      slot.name = from.name
    end
    cargo[index] = slot
  end
  cargo.get_contents = function()
    local out = {}
    for index = 1, #cargo do
      local slot = cargo[index]
      if slot.count > 0 then
        out[#out + 1] = { name = slot.name, quality = 'normal', count = slot.count }
      end
    end
    return out
  end
  cargo.is_empty = function()
    for index = 1, #cargo do
      if cargo[index].count > 0 then return false end
    end
    return true
  end
  return cargo
end

local function hub(counts)
  unit = unit + 1
  local value = { valid = true, type = 'space-platform-hub', unit_number = unit, in_transit = {}, reads = 0, stock_reads = 0 }
  local inv = hub_inventory(counts)
  local contents = inv.get_contents
  inv.get_contents = function()
    value.stock_reads = value.stock_reads + 1
    return contents()
  end
  value.get_inventory = function(kind)
    assert_eq(kind, defines.inventory.hub_main)
    return inv
  end
  value.get_logistic_point = function(kind)
    assert_eq(kind, defines.logistic_member_index.space_platform_hub_requester)
    value.reads = value.reads + 1
    return { targeted_items_deliver = value.in_transit }
  end
  value.get_logistic_sections = function() return { sections_count = 0, add_section = function() return nil end } end
  value.create_cargo_pod = function()
    local pod = { valid = true, cargo = cargo_inventory() }
    pod.get_inventory = function(kind)
      assert_eq(kind, defines.inventory.cargo_unit)
      return pod.cargo
    end
    pod.destroy = function() end
    setmetatable(pod, { __newindex = function(self, key, destination)
      if key == 'cargo_pod_destination' then
        rawset(self, key, destination)
        for _, entry in ipairs(pod.cargo.get_contents()) do
          table.insert(destination.station.in_transit, { name = entry.name, quality = 'normal', count = entry.count })
        end
      end
    end })
    created[#created + 1] = pod
    return pod
  end
  return value
end

local function platform(index, hub_value, location)
  local p = { index = index, valid = true, hub = hub_value, force = { name = 'player' }, scheduled_for_deletion = 0,
    space_location = location and { name = location } or nil, can_leave_current_location = function() return true end }
  hub_value.surface = { platform = p }
  return p
end

local function assign(platform_value, filter)
  filter.id = 1
  filter.from, filter.to, filter.items = filter.from or {}, filter.to or {}, filter.items or {}
  filter.proxy = filter.proxy == true
  filter.supply = filter.supply == 'planet' and 'planet' or 'platform'
  storage.v2[platform_value.index] = { next_id = 2, filters = { filter }, sections = {}, applied_location = false }
  filters.locate(platform_value)
  dispatcher.index(platform_value)
end

local function transport(name)
  return { name = name, kind = 'transport', source = 'platforms', from = { vulcanus = true }, to = { nauvis = true },
    items = { { name = IRON, min = 400 } } }
end

local function reserve(name, min)
  return { name = name, kind = 'reserve', source = 'platforms', items = { { name = IRON, min = min } } }
end

local function depot(name)
  return { name = name, kind = 'depot', supply = 'planet', from = { nauvis = true }, proxy = true,
    items = { { name = IRON, min = 100 } } }
end

local function stock(hub_value, name)
  return hub_value.get_inventory(defines.inventory.hub_main).get_item_count{ name = name, quality = 'normal' }
end

local function iron(hub_value)
  return stock(hub_value, IRON)
end

local function levels(hub_value)
  local parts = {}
  for _, name in ipairs(MANY) do parts[#parts + 1] = tostring(stock(hub_value, name)) end
  return table.concat(parts, ',')
end

local function cargo_of(pod)
  local total = 0
  for _, entry in ipairs(pod.get_inventory(defines.inventory.cargo_unit).get_contents()) do
    total = total + entry.count
  end
  return total
end

local function indexed(...)
  local list = {}
  for _, platform_value in ipairs({ ... }) do
    list[#list + 1] = { index = platform_value.index, platform = platform_value }
  end
  return list
end

local function fresh()
  created, unit = {}, 0
  storage.v2 = {}
  dispatcher.reset()
end

describe('the pod dispatcher pass on a fake world', function()
  it('still reads stored and directly addressed cargo on a landing pad without a platform', function()
    local pad = {
      valid = true, type = 'cargo-landing-pad',
      get_inventory = function(kind)
        assert_eq(kind, defines.inventory.cargo_landing_pad_main)
        return hub_inventory({ [IRON] = 10 })
      end,
      get_logistic_point = function(kind)
        assert_eq(kind, defines.logistic_member_index.cargo_landing_pad_requester)
        return { targeted_items_deliver = {{ name = IRON, quality = 'rare', count = 8 }} }
      end,
    }
    local stored, pending = pods.read(pad)
    assert_eq(stored, { [IRON .. '|normal'] = 10 })
    assert_eq(pending, { [IRON .. '|rare'] = 8 })
  end)

  it('moves the shortage from a transport to a reserve by one pod and stays idle after it', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    local list = indexed(giver, taker)
    dispatcher.pass(list, 100)
    assert_eq(#created, 1)
    assert_eq(created[1].cargo_pod_destination.station, taker_hub)
    assert_eq(cargo_of(created[1]), 200)
    assert_eq(iron(giver_hub), 200)
    assert_eq(iron(taker_hub), 0)
    assert_eq(storage.dispatch.seen[2].items[IRON .. '|normal'], 200)
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
  end)

  it('counts the cargo in transit and reads only the donors the plan reached', function()
    fresh()
    local first_hub, second_hub, taker_hub = hub({ [IRON] = 400 }), hub({ [IRON] = 400 }), hub({})
    taker_hub.in_transit = { { name = IRON, quality = 'normal', count = 200 } }
    local first = platform(1, first_hub, 'nauvis')
    local second = platform(2, second_hub, 'nauvis')
    local taker = platform(3, taker_hub, 'nauvis')
    assign(first, transport('a'))
    assign(second, transport('b'))
    assign(taker, reserve('in', 200))
    local list = indexed(first, second, taker)
    dispatcher.pass(list, 100)
    assert_eq(#created, 0)
    assert_eq(first_hub.stock_reads, 0)
    assert_eq(second_hub.stock_reads, 0)
    taker_hub.in_transit[1].count = 50
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
    assert_eq(cargo_of(created[1]), 150)
    assert_eq(iron(first_hub), 250)
    assert_eq(iron(second_hub), 400)
    assert_eq(first_hub.stock_reads, 1)
    assert_eq(second_hub.stock_reads, 0)
    assert_eq(first_hub.reads, 0, 'A donor needs no inbound cargo lookup')
  end)

  it('reserves space for an ordinary planet order on a platform-only receiver and sends only the residual shortage', function()
    fresh()
    local donor, receiver = platform(1, hub({ [IRON] = 400 }), 'nauvis'), platform(2, hub({}), 'nauvis')
    assign(donor, transport('out'))
    assign(receiver, reserve('from platforms', 200))
    receiver.can_leave_current_location = function() return false end
    local searches, loads = 0, 0
    local staging = hub_inventory({ [IRON] = 60, ['copper-plate'] = 100 })
    local force, surface = receiver.force, {}
    force.index, force.logistic_networks = 1, {}
    force.get_entity_count = function(name) return name == 'rocket-silo' and 1 or 0 end
    prototypes.get_entity_filtered = function() return { ['rocket-silo'] = {} } end
    local silo = { valid = true, surface = surface, force = force, transitional_request_target = receiver, get_inventory = function(kind)
      assert_eq(kind, defines.inventory.rocket_silo_rocket)
      loads = loads + 1
      return staging
    end, get_logistic_point = function()
      return { targeted_items_deliver = {{ name = IRON, quality = 'normal', count = 20 }} }
    end }
    surface.find_entities_filtered = function()
      searches = searches + 1
      return { silo }
    end
    game.planets = { nauvis = { surface = surface } }
    game.surfaces, game.forces = { surface }, { force }
    receiver.hub.in_transit = {{ name = IRON, quality = 'normal', count = 20 }}
    local free = 2
    receiver.hub.get_inventory(defines.inventory.hub_main).count_empty_stacks = function() return free end
    local list = indexed(donor, receiver)
    dispatcher.pass(list, 100)
    assert_eq(#created, 0, 'Copper reserved the second empty slot')
    free = 3
    dispatcher.pass(list, 110)
    assert_eq({#created, cargo_of(created[1]), searches, loads}, {1, 100, 1, 2},
      'Even outside a network the silo is found only once, but its cargo is read on each pass')
    silo.transitional_request_target = nil
    receiver.hub.in_transit = {{ name = IRON, quality = 'normal', count = 200 }}
    dispatcher.pass(list, 120)
    assert_eq({#created, searches, loads}, {1, 1, 2}, 'Cargo already addressed to the hub covers its whole quota')
  end)

  it('shares the last empty stack with 14 inbound normal plates, never with a different item or quality', function()
    local receiver = hub({})
    local inv = pods.inventory(receiver)
    inv.count_empty_stacks = function() return 1 end
    inv.get_insertable_count = function() return 100 end
    local pending = { ['iron-plate|normal'] = 14 }
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 86)
    assert_eq(pods.capacity(receiver, IRON, 'rare', pending), 0)
    assert_eq(pods.capacity(receiver, 'copper-plate', 'normal', pending), 0)
    pending['iron-plate|normal'] = 114
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 0)
    inv.get_insertable_count = function() return 20 end
    pending['iron-plate|normal'] = 14
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 6, 'The physical insertion limit applies before the reservation')
  end)

  it('fills matching partial stacks before charging other pairs whole slots', function()
    local receiver = hub({ [IRON] = 90, ['copper-plate'] = 90 })
    local inv = pods.inventory(receiver)
    inv.count_empty_stacks = function() return 1 end
    inv.get_insertable_count = function() return 110 end
    local pending = { ['iron-plate|normal'] = 14, ['copper-plate|normal'] = 10 }
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 96)
    pending['copper-plate|normal'] = 11
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 0)
    pending['iron-plate|normal'] = 3
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 7)
    pending['copper-plate|normal'] = 250
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 7, 'Only the physical partial stack is still usable')
  end)

  it('keeps exact filtered slots for their pair and ignores partial stacks beyond the bar', function()
    local receiver = hub({})
    local inv = pods.inventory(receiver)
    inv[1], inv[2], inv[3] = {valid_for_read = false}, {valid_for_read = false}, stack('copper-plate', 1)
    inv.supports_bar = function() return true end
    inv.get_bar = function() return 3 end
    inv.is_filtered = function() return true end
    local filter = {name = IRON, quality = 'normal', comparator = '='}
    inv.get_filter = function(index) return index == 1 and filter or nil end
    inv.get_insertable_count = function(pair)
      return filter.name == pair.name and filter.quality == pair.quality and 200 or 100
    end
    local pending = { ['iron-plate|normal'] = 14, ['copper-plate|normal'] = 101 }
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 86, 'Copper cannot use the exact iron filter or its barred partial stack')
    filter.name = 'copper-plate'
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 0, 'One more copper plate needs the unfiltered slot')
    pending['copper-plate|normal'] = 100
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 86, 'All copper fits in its filtered slot')
    filter.quality = 'rare'
    assert_eq(pods.capacity(receiver, IRON, 'normal', pending), 0, 'Rare copper space cannot hold normal copper')
  end)

  it('skips a platform destroyed or left without a hub since the circle cache', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    local list = indexed(giver, taker)
    taker.valid = false
    dispatcher.pass(list, 100)
    assert_eq(#created, 0)
    taker.valid = true
    taker_hub.valid = false
    dispatcher.pass(list, 110)
    assert_eq(#created, 0)
    assert_eq(taker_hub.reads, 0)
    taker_hub.valid = true
    dispatcher.pass(list, 120)
    assert_eq(#created, 1)
    assert_eq(taker_hub.reads, 1)
  end)

  it('stops serving a hub that lost its last assignment', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    storage.v2[1].filters = {}
    dispatcher.index(giver)
    dispatcher.pass(indexed(giver, taker), 100)
    assert_eq(#created, 0)
    assert_eq(iron(giver_hub), 400)
    assert_nil(storage.dispatch.where[1])
    assert_nil(storage.dispatch.given[1])
  end)

  it('keeps the item a depot found dry from stopping a reserve served by a depot supplier', function()
    fresh()
    local depot_hub, store_hub, reserve_hub = hub({}), hub({ [IRON] = 100 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local store = platform(2, store_hub, 'nauvis')
    local reserve_platform = platform(3, reserve_hub, 'nauvis')
    assign(depot_platform, depot('depot'))
    assign(store, depot('store'))
    assign(reserve_platform, reserve('reserve', 100))
    dispatcher.pass(indexed(depot_platform, store, reserve_platform), 100)
    assert_eq(iron(depot_hub), 0)
    assert_eq(#created, 1)
    assert_eq(created[1].cargo_pod_destination.station, reserve_hub)
    assert_eq(cargo_of(created[1]), 100)
    assert_eq(iron(store_hub), 0)
  end)

  it('moves the shortage from a proxy depot supplied by the planet to a transport collector by one pod', function()
    fresh()
    local depot_hub, carrier_hub = hub({ [IRON] = 400 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local carrier = platform(2, carrier_hub, 'nauvis')
    assign(depot_platform, { name = 'depot', kind = 'depot', supply = 'platform', proxy = true,
      from = { nauvis = true }, items = { { name = IRON, min = 200 } } })
    assign(carrier, { name = 'carrier', kind = 'transport', source = 'platforms', from = { nauvis = true },
      to = { aquilo = true }, sink = 'any', items = { { name = IRON, min = 200 } } })
    local list = indexed(depot_platform, carrier)
    dispatcher.pass(list, 100)
    assert_eq(#created, 1)
    assert_eq(created[1].cargo_pod_destination.station, carrier_hub)
    assert_eq(cargo_of(created[1]), 200)
    assert_eq(iron(depot_hub), 200)
    assert_eq(iron(carrier_hub), 0)
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
  end)

  it('moves the shortage from a proxy depot supplied by platforms to a transport collector by one pod', function()
    fresh()
    local depot_hub, carrier_hub = hub({ [IRON] = 400 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local carrier = platform(2, carrier_hub, 'nauvis')
    assign(depot_platform, depot('depot'))
    assign(carrier, { name = 'carrier', kind = 'transport', source = 'platforms', from = { nauvis = true },
      to = { aquilo = true }, sink = 'any', items = { { name = IRON, min = 200 } } })
    local list = indexed(depot_platform, carrier)
    dispatcher.pass(list, 100)
    assert_eq(#created, 1)
    assert_eq(created[1].cargo_pod_destination.station, carrier_hub)
    assert_eq(cargo_of(created[1]), 200)
    assert_eq(iron(depot_hub), 200)
    assert_eq(iron(carrier_hub), 0)
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
  end)

  it('launches a pod for each shortage up to the pass budget from one depot', function()
    fresh()
    local counts, request = {}, {}
    for index, name in ipairs(MANY) do
      counts[name], request[index] = 100, { name = name, min = 10 }
    end
    local depot_hub, carrier_hub = hub(counts), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local carrier = platform(2, carrier_hub, 'nauvis')
    assign(depot_platform, { name = 'depot', kind = 'depot', supply = 'platform', proxy = true,
      from = { nauvis = true }, items = request })
    assign(carrier, { name = 'carrier', kind = 'transport', source = 'platforms', from = { nauvis = true },
      to = { aquilo = true }, items = request })
    local list = indexed(depot_platform, carrier)
    dispatcher.pass(list, 100)
    assert_eq(#created, dispatcher.MAX_PODS)
    assert_eq(levels(depot_hub), '90,90,90,90,90,90,100')
    dispatcher.pass(list, 110)
    assert_eq(#created, #MANY)
    assert_eq(levels(depot_hub), '90,90,90,90,90,90,90')
    dispatcher.pass(list, 120)
    assert_eq(#created, #MANY)
    assert_eq(levels(depot_hub), '90,90,90,90,90,90,90')
    for _, pod in ipairs(created) do
      assert_eq(pod.cargo_pod_destination.station, carrier_hub)
      assert_eq(cargo_of(pod), 10)
    end
  end)

  it('keeps a depot supplied by the planet from feeding a transport collector without the proxy', function()
    fresh()
    local depot_hub, carrier_hub = hub({ [IRON] = 400 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local carrier = platform(2, carrier_hub, 'nauvis')
    assign(depot_platform, { name = 'depot', kind = 'depot', supply = 'platform',
      from = { nauvis = true }, items = { { name = IRON, min = 200 } } })
    assign(carrier, { name = 'carrier', kind = 'transport', source = 'platforms', from = { nauvis = true },
      to = { aquilo = true }, sink = 'any', items = { { name = IRON, min = 200 } } })
    dispatcher.pass(indexed(depot_platform, carrier), 100)
    assert_eq(#created, 0)
    assert_eq(iron(depot_hub), 400)
    assert_eq(iron(carrier_hub), 0)
  end)

  it('sends nothing to a transport that gives the item on this orbit', function()
    fresh()
    local depot_hub, carrier_hub = hub({ [IRON] = 400 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local carrier = platform(2, carrier_hub, 'nauvis')
    assign(depot_platform, { name = 'depot', kind = 'depot', supply = 'platform', proxy = true,
      from = { nauvis = true }, items = { { name = IRON, min = 200 } } })
    assign(carrier, { name = 'carrier', kind = 'transport', source = 'platforms', from = { nauvis = true },
      to = { nauvis = true }, sink = 'any', items = { { name = IRON, min = 200 } } })
    dispatcher.pass(indexed(depot_platform, carrier), 100)
    assert_eq(#created, 0)
    assert_eq(iron(depot_hub), 400)
    assert_eq(iron(carrier_hub), 0)
  end)
end)

prototypes = nil
stubs.remove()
