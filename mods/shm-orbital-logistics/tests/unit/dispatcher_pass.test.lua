local stubs = require('stubs.factorio')

local handle = stubs.install()
defines.inventory.hub_main = 2
defines.inventory.cargo_unit = 3
defines.logistic_member_index = { space_platform_hub_requester = 1 }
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
  inv.get_insertable_count = function() return 100000 end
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
  local value = { valid = true, type = 'space-platform-hub', unit_number = unit, in_transit = {}, reads = 0 }
  local inv = hub_inventory(counts)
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
  return { index = index, valid = true, hub = hub_value, force = { name = 'player' }, scheduled_for_deletion = 0,
    space_location = location and { name = location } or nil }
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
    assert_eq(first_hub.reads, 0)
    assert_eq(second_hub.reads, 0)
    taker_hub.in_transit[1].count = 50
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
    assert_eq(cargo_of(created[1]), 150)
    assert_eq(iron(first_hub), 250)
    assert_eq(iron(second_hub), 400)
    assert_eq(first_hub.reads, 1)
    assert_eq(second_hub.reads, 0)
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
    assert_eq(taker_hub.reads, 2)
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
