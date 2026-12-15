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
local marker = require('prototypes.marker')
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

local function transport(name, cargo)
  return { name = name, kind = 'transport', source = 'platforms', from = { vulcanus = true }, to = { nauvis = true },
    items = { { name = cargo or IRON, min = 400 } } }
end

local function reserve(name, min, cargo)
  return { name = name, kind = 'reserve', source = 'platforms', items = { { name = cargo or IRON, min = min } } }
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
  storage.v2_group_updates = nil
  dispatcher.reset()
end

local function shared_receiver(p, first, second, third)
  local function block(min) return { items = { { name = IRON, min = min } } } end
  local previous = settings
  settings = { global = { [filters.SETTING] = { value = false } } }
  assert(filters.set(p, { id = 1, kind = 'reserve', source = 'any', blocks = { block(first), block(second) } }))
  assert(filters.set(p, { id = 5, kind = 'reserve', source = 'any', blocks = { block(third) } }))
  settings = previous
  dispatcher.index(p)
end

local function proxy_lock(platform_value, id, cargo)
  local slots = { marker.filter('depot', 'hold', platform_value.index, id), { value = { name = cargo }, min = 0, request_from = 'all' } }
  local section = { valid = true, is_manual = true, group = '', index = 1, active = false, get_slot = function(i) return slots[i] end }
  platform_value.hub.get_logistic_sections = function()
    return { sections_count = 1, get_section = function() return section end, add_section = function() return nil end }
  end
  return section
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

  it('sends one 40-item pod for a target of 60 + 40 + 20 with 50 stored and 30 inbound, then waits for it', function()
    fresh()
    local donor = platform(1, hub({ [IRON] = 200 }), 'nauvis')
    local receiver = platform(2, hub({ [IRON] = 50 }), 'nauvis')
    assign(donor, transport('out'))
    shared_receiver(receiver, 60, 40, 20)
    receiver.hub.in_transit = { { name = IRON, quality = 'normal', count = 30 } }
    local list = indexed(donor, receiver)
    dispatcher.pass(list, 100)
    assert_eq({ #created, cargo_of(created[1]), iron(donor.hub), receiver.hub.stock_reads, receiver.hub.reads }, { 1, 40, 160, 1, 1 })
    dispatcher.pass(list, 110)
    assert_eq({ #created, iron(donor.hub), storage.dispatch.seen[2].items }, { 1, 160, {} })
  end)

  it('replays the paced 300-platform windows with the same deliveries and one incoming read per visited receiver', function()
    fresh()
    local list, receivers, visits = { by_index = {} }, {}, {}
    local copper = 'copper-plate'
    for i = 1, 300 do
      local counts = { [IRON] = i % 2 == 1 and 4000 or 120 }
      if i <= 2 then counts[copper] = 10 end
      local p = platform(i, hub(counts), 'nauvis')
      list[#list + 1] = { index = i, platform = p }
      list.by_index[i] = p
      if i % 2 == 0 then receivers[#receivers + 1] = p.hub end
    end
    local function configure(split)
      local previous = settings
      settings = { global = { [filters.SETTING] = { value = false } } }
      for i, row in ipairs(list) do
        local giver = i % 2 == 1
        local kind = giver and 'transport' or (i % 4 == 0 and 'depot' or 'reserve')
        local items = { { name = IRON, min = split and 40 or 120 } }
        if i <= 2 then items[2] = { name = copper, min = 10 } end
        local blocks = { { items = items } }
        if split then table.insert(blocks, 1, { items = { { name = IRON, min = 60 } } }) end
        local policy = { id = 1, kind = kind, from = giver and { fulgora = true } or { nauvis = true },
          to = giver and { nauvis = true } or {}, source = 'any', supply = 'platform', blocks = blocks }
        assert(filters.set(row.platform, policy))
        if split then
          policy.id, policy.blocks = 2, { { items = { { name = IRON, min = 20 } } } }
          assert(filters.set(row.platform, policy))
        end
        dispatcher.index(row.platform)
      end
      settings = previous
    end
    local function set_stock(receiver, count)
      for _, slot in ipairs(receiver.get_inventory(defines.inventory.hub_main)) do
        if slot.name == IRON then
          slot.count = math.min(count, 100)
          slot.valid_for_read = slot.count > 0
          count = count - slot.count
        end
      end
      assert_eq(count, 0)
    end
    local function withdraw(first, last)
      for i = first, last do
        assert_eq(iron(receivers[i]), 120)
        set_stock(receivers[i], 0)
      end
    end
    local function readings()
      local stock_count, incoming = 0, 0
      for _, row in ipairs(list) do
        stock_count = stock_count + row.platform.hub.stock_reads
        incoming = incoming + row.platform.hub.reads
      end
      return stock_count, incoming
    end
    configure(false)
    dispatcher.pass(list, 0)
    local landed = 0
    for mode = 1, 2 do
      if mode == 2 then configure(true) end
      local first_pod, first_stock, first_incoming, first_cursor
      for tick = 0, 10070, 10 do
        if tick == 300 then withdraw(1, 150) end
        if tick == 2000 then
          first_pod, first_cursor = #created, storage.dispatch.orbits['player/nauvis'].cursor % 150
          first_stock, first_incoming = readings()
        end
        for offset = tick - 2009, tick - 2000 do
          if offset >= 0 and offset < 90 * 36 and offset % 36 == 0 then
            local first = offset / 36 % 30 * 5 + 1
            withdraw(first, first + 4)
          end
        end
        dispatcher.pass(list, (mode - 1) * 10080 + tick)
        while landed < #created do
          landed = landed + 1
          local pod = created[landed]
          local receiver = pod.cargo_pod_destination.station
          assert_eq({ cargo_of(pod), iron(receiver) }, { 120, 0 })
          set_stock(receiver, 120)
          receiver.in_transit = {}
        end
        if tick == 5590 then
          local stock_count, incoming = readings()
          local served = {}
          for i = first_pod + 1, #created do
            local id = created[i].cargo_pod_destination.station.unit_number
            served[id] = (served[id] or 0) + 1
          end
          for _, receiver in ipairs(receivers) do assert_eq(served[receiver.unit_number], 3) end
          visits[mode] = { first_cursor, stock_count - first_stock, incoming - first_incoming, #created - first_pod }
        end
      end
    end
    assert_eq(visits, { { 50, 8821, 8371, 450 }, { 146, 8845, 8395, 450 } })
  end)

  it('uses the controller index without probing 149 unused donors or constructing their offers', function()
    fresh()
    local list = { by_index = {} }
    for i = 1, 150 do
      local p = platform(i, hub({ [IRON] = 100 }), 'nauvis')
      assign(p, transport('donor'))
      list[i], list.by_index[i] = { index = i, platform = p }, p
    end
    local receiver = platform(151, hub({}), 'nauvis')
    assign(receiver, reserve('collector', 40))
    list[151], list.by_index[151] = { index = 151, platform = receiver }, receiver
    local looked_up, consulted = {}, {}
    local get_hub = filters.hub_of
    filters.hub_of = function(p)
      looked_up[p.index] = true
      return get_hub(p)
    end
    local given = storage.dispatch.given
    storage.dispatch.given = setmetatable({}, { __index = function(_, id)
      consulted[id] = true
      return given[id]
    end })
    local ok, err = pcall(dispatcher.pass, list, 100)
    filters.hub_of, storage.dispatch.given = get_hub, given
    assert(ok, err)
    assert_eq({ #created, cargo_of(created[1]), iron(list.by_index[1].hub) }, { 1, 40, 60 })
    for id = 2, 150 do
      assert_nil(looked_up[id], 'Unvisited donor hub ' .. id)
      assert_nil(consulted[id], 'Unused offer from donor ' .. id)
    end
  end)

  it('backfills a saved dispatch index and invalidates the cached donor order on departure and return', function()
    fresh()
    local donor = platform(1, hub({ [IRON] = 100 }), 'nauvis')
    local receiver = platform(2, hub({}), 'nauvis')
    assign(donor, transport('out'))
    assign(receiver, reserve('in', 30))
    local st = storage.dispatch
    local orbit = st.orbits['player/nauvis']
    orbit.members = nil
    st.given[1].requests, st.given[2].requests = nil, nil
    local list = { by_index = { donor, receiver } }
    dispatcher.pass(list, 100)
    assert_eq({ #created, cargo_of(created[1]), orbit.giver_order }, { 1, 30, { 1 } })
    receiver.hub.in_transit = {}
    donor.space_location = { name = 'gleba' }
    dispatcher.index(donor)
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
    donor.space_location = { name = 'nauvis' }
    dispatcher.index(donor)
    dispatcher.pass(list, 120)
    assert_eq({ #created, cargo_of(created[2]), iron(donor.hub) }, { 2, 30, 40 })
  end)

  it('uses the quota only for a never-visited collector and the measured shortage only through tick 120', function()
    fresh()
    local collector = platform(1, hub({}), 'nauvis')
    assign(collector, reserve('iron reserve', 120))
    local supplier = platform(2, hub({ [IRON] = 120 }), 'gleba')
    local hold = proxy_lock(supplier, 1, IRON)
    assign(supplier, depot('arriving proxy'))
    local function on_arrival(seen)
      supplier.space_location = { name = 'gleba' }
      dispatcher.index(supplier)
      storage.dispatch.seen[collector.index] = seen
      local previous_tick = game.tick
      game.tick = 121
      supplier.space_location = { name = 'nauvis' }
      dispatcher.index(supplier)
      game.tick = previous_tick
      return hold.active
    end
    local measured = { [IRON .. '|normal'] = 120 }
    assert_true(on_arrival(nil))
    assert_false(on_arrival({ tick = 1, items = {} }))
    assert_true(on_arrival({ tick = 1, items = measured }))
    assert_false(on_arrival({ tick = 0, items = measured }), 'A shortage observed 121 ticks ago has expired')
    assert_false(on_arrival({ tick = 0, items = {} }), 'An expired empty snapshot is not a request')
    storage.v2_group_updates = { [collector.index] = collector }
    assert_true(on_arrival({ tick = 0, items = {} }), 'A queued policy change leaves demand unknown independently of the snapshot')
    storage.v2_group_updates = nil
    assert_eq({ collector.hub.stock_reads, collector.hub.reads }, { 0, 0 })
    dispatcher.pass(indexed(collector, supplier), 130)
    assert_eq({ #created, cargo_of(created[1]) }, { 1, 120 })
    dispatcher.pass(indexed(collector, supplier), 140)
    assert_false(hold.active)
  end)

  it('keeps the proxy open after visiting 326 full collectors even when some observations have already expired', function()
    fresh()
    local proxy = platform(1, hub({ [IRON] = 100 }), 'nauvis')
    local hold = proxy_lock(proxy, 1, IRON)
    assign(proxy, depot('iron proxy'))
    local list = { by_index = { proxy } }
    for index = 2, 327 do
      local full = platform(index, hub({ [IRON] = 120 }), 'nauvis')
      assign(full, reserve('full collector', 120))
      list.by_index[index] = full
    end
    for slice = 1, 42 do
      dispatcher.pass(list, slice * 10)
      assert_eq(hold.active, slice < 14, 'Proxy lock on slice ' .. slice)
    end
    local reads, incoming, expired = 0, 0, 0
    for index, p in pairs(list.by_index) do
      reads, incoming = reads + p.hub.stock_reads, incoming + p.hub.reads
      local seen = assert(storage.dispatch.seen[index])
      if p ~= proxy and 420 - seen.tick > dispatcher.FRESH_TICKS then expired = expired + 1 end
    end
    assert_true(expired > 0)
    assert_eq({ reads, incoming, #created }, { 42 * 25, 42 * 25, 0 })
  end)

  it('skips a queued receiver, serves the next orbit and resumes deliveries after the update', function()
    fresh()
    local a, b = platform(1, hub({ [IRON] = 200 }), 'nauvis'), platform(2, hub({}), 'nauvis')
    local c, d = platform(3, hub({ [IRON] = 200 }), 'gleba'), platform(4, hub({}), 'gleba')
    local outbound = transport('other orbit')
    outbound.to = { gleba = true }
    assign(a, transport('out'))
    assign(c, outbound)
    shared_receiver(b, 60, 40, 20)
    shared_receiver(d, 60, 40, 20)
    storage.v2_group_updates = { [b.index] = b }
    local list = indexed(a, b, c, d)
    dispatcher.pass(list, 100)
    assert_eq({ #created, created[1].cargo_pod_destination.station, cargo_of(created[1]), b.hub.stock_reads }, { 1, d.hub, 120, 0 })
    storage.v2_group_updates = nil
    dispatcher.pass(list, 110)
    assert_eq({ #created, created[2].cargo_pod_destination.station, cargo_of(created[2]) }, { 2, b.hub, 120 })
  end)

  it('delivers copper between ready hubs in the same pass even with a queued copper donor and a full slice of queued receivers', function()
    fresh()
    local copper = 'copper-plate'
    local queued_donor = platform(1, hub({ [copper] = 90 }), 'nauvis')
    assign(queued_donor, transport('stale copper offer', copper))
    local pending = { [1] = queued_donor }
    local list = indexed(queued_donor)
    for i = 2, dispatcher.MAX_VISITS + 1 do
      local queued = platform(i, hub({}), 'nauvis')
      assign(queued, reserve('stale iron demand', 50))
      pending[i] = queued
      list[#list + 1] = { index = i, platform = queued }
    end
    local donor = platform(#list + 1, hub({ [copper] = 100, [IRON] = 200 }), 'nauvis')
    local receiver = platform(#list + 2, hub({}), 'nauvis')
    local offer = transport('ready copper and iron', copper)
    offer.items[2] = { name = IRON, min = 200 }
    assign(donor, offer)
    assign(receiver, reserve('ready copper demand', 40, copper))
    for _, entry in ipairs(indexed(donor, receiver)) do list[#list + 1] = entry end
    storage.v2_group_updates = pending
    dispatcher.pass(list, 100)
    assert_eq(#created, 1, 'The ready receiver must not wait behind queued hubs')
    assert_true(created[1].cargo_pod_destination.station == receiver.hub)
    assert_eq(created[1].cargo.get_contents(), { { name = copper, quality = 'normal', count = 40 } })
    assert_eq({ stock(donor.hub, copper), iron(donor.hub), stock(queued_donor.hub, copper) }, { 60, 200, 90 })
    for _, queued in pairs(pending) do
      assert_eq({ queued.hub.stock_reads, queued.hub.reads }, { 0, 0 })
      assert_nil(storage.dispatch.seen[queued.index])
    end
  end)

  it('raises a proxy lock for known demand and keeps it until a queued potential collector can be ruled out', function()
    fresh()
    local proxy = platform(1, hub({ [IRON] = 100 }), 'nauvis')
    local hold = proxy_lock(proxy, 1, IRON)
    assign(proxy, depot('proxy to the pad'))
    local updating = platform(2, hub({}), 'nauvis')
    local empty = reserve('previously empty group', 0)
    empty.items = {}
    assign(updating, empty)
    local ready = platform(3, hub({}), 'nauvis')
    assign(ready, reserve('ready collector', 60))
    local supplier = platform(4, hub({}), 'nauvis')
    assign(supplier, transport('unloading only'))
    local list = indexed(proxy, updating, ready, supplier)
    ready.hub.in_transit = { { name = IRON, quality = 'normal', count = 60 } }
    dispatcher.pass(list, 90)
    assert_false(hold.active)

    storage.v2_group_updates = { [updating.index] = updating }
    ready.hub.in_transit = {}
    dispatcher.pass(list, 100)
    assert_eq(#created, 1)
    assert_true(created[1].cargo_pod_destination.station == ready.hub)
    assert_eq(cargo_of(created[1]), 60)
    assert_true(hold.active, 'Known demand can still raise a lock')
    dispatcher.pass(list, 110)
    assert_eq(#created, 1)
    assert_true(hold.active, 'The ready collector is full but the updated group might introduce demand')
    assert_eq({ updating.hub.stock_reads, updating.hub.reads }, { 0, 0 })

    storage.v2_group_updates = { [supplier.index] = supplier }
    storage.v2[supplier.index].version = 1
    dispatcher.pass(list, 120)
    assert_true(hold.active, 'An out-of-date routing index cannot rule out a collector')
    dispatcher.index(supplier)
    dispatcher.pass(list, 130)
    assert_false(hold.active, 'A transport that can only unload here leaves no collector demand unknown')
  end)

  it('spends at most one visit budget across two ready orbits', function()
    fresh()
    local list, receivers = {}, {}
    for _, orbit in ipairs({ { 'gleba', 2 }, { 'nauvis', dispatcher.MAX_VISITS } }) do
      local location = orbit[1]
      local donor = platform(#list + 1, hub({ [IRON] = 100 }), location)
      local offer = transport('out')
      offer.to = { [location] = true }
      assign(donor, offer)
      list[#list + 1] = { index = donor.index, platform = donor }
      for _ = 1, orbit[2] do
        local full = platform(#list + 1, hub({ [IRON] = 1 }), location)
        assign(full, reserve('full', 1))
        list[#list + 1] = { index = full.index, platform = full }
        receivers[#receivers + 1] = full
      end
    end
    dispatcher.pass(list, 100)
    local visits = 0
    for _, receiver in ipairs(receivers) do visits = visits + receiver.hub.stock_reads end
    assert_eq({ visits, #created }, { dispatcher.MAX_VISITS, 0 })
  end)

  it('keeps iron locked for a 120-plate collector when the same hub starts holding copper and the supplier has no hatch', function()
    fresh()
    local copper = 'copper-plate'
    local source = platform(1, hub({ [IRON] = 200 }), 'nauvis')
    local iron_lock = proxy_lock(source, 1, IRON)
    assign(source, depot('iron proxy'))
    local launch = source.hub.create_cargo_pod
    source.hub.create_cargo_pod = function() return nil end
    local mixed = platform(2, hub({ [copper] = 30 }), 'nauvis')
    shared_receiver(mixed, 60, 40, 20)
    local list = indexed(source, mixed)
    dispatcher.pass(list, 100)
    assert_true(iron_lock.active)
    assert_eq(filters.shared_quota(mixed, 1, IRON .. '|normal').total, 120)
    local before = settings
    settings = { global = { [filters.SETTING] = { value = false } } }
    local copper_proxy = depot('copper proxy')
    copper_proxy.items, copper_proxy.id = { { name = copper, min = 30 } }, 8
    assert_eq(filters.set(mixed, copper_proxy), 8)
    settings = before
    local copper_lock = proxy_lock(mixed, 8, copper)
    dispatcher.index(mixed)
    dispatcher.pass(list, 110)
    assert_true(iron_lock.active, 'Adding a copper hold cannot erase an outstanding iron quota')
    assert_false(copper_lock.active)
    assert_eq({ #created, iron(source.hub), mixed.hub.stock_reads, mixed.hub.reads }, { 0, 200, 2, 2 })
    source.hub.create_cargo_pod = launch
    dispatcher.pass(list, 120)
    assert_eq({ #created, cargo_of(created[1]) }, { 1, 120 })
    dispatcher.pass(list, 130)
    assert_false(iron_lock.active)
  end)

  it('a depot that can only accept from transports does not hold a different depot closed to the pad', function()
    fresh()
    local supplier = platform(1, hub({ [IRON] = 100 }), 'nauvis')
    local hold = proxy_lock(supplier, 1, IRON)
    assign(supplier, depot('iron proxy'))
    local list = indexed(supplier)
    dispatcher.pass(list, 100)
    assert_false(hold.active)
    local other = platform(2, hub({}), 'nauvis')
    local request = depot('from transports only')
    request.proxy = false
    assign(other, request)
    assert_false(hold.active, 'Indexing a non-collector may not raise an unrelated proxy lock')
    dispatcher.pass(indexed(supplier, other), 110)
    assert_false(hold.active)
    assert_eq({ #created, iron(supplier.hub) }, { 0, 100 })

    local before = settings
    settings = { global = { [filters.SETTING] = { value = false } } }
    assert_eq(filters.set(other, { id = 2, kind = 'reserve', source = 'platforms', items = { { name = IRON, quality = 'rare', min = 120 } } }), 2)
    settings = before
    dispatcher.index(other)
    assert_false(hold.active, 'Adding a collector of rare iron must not hold normal iron for its depot')
    local reads = other.hub.stock_reads
    dispatcher.pass(indexed(supplier, other), 120)
    assert_false(hold.active)
    assert_eq({ storage.dispatch.seen[other.index].items, #created, other.hub.stock_reads - reads }, { { [IRON .. '|rare'] = 120 }, 0, 1 })
  end)

  it('leaves legacy stone open after an unrelated reserve edit even when ten busy orbits spend the next hundred ticks of pod budgets', function()
    fresh()
    local subject = platform(1, hub({}), 'nauvis')
    local hold = proxy_lock(subject, 3, 'stone-brick')
    local records = {
      { id = 1, kind = 'reserve', source = 'planet', from = { nauvis = true }, to = {}, items = { { name = IRON, min = 200 } } },
      { id = 2, kind = 'transport', source = 'planet', sink = 'platforms', from = { fulgora = true }, to = { nauvis = true },
        items = { { name = 'copper-plate', quality = 'rare', min = 50 }, { name = 'steel-plate', min = 100 } } },
      { id = 3, kind = 'depot', supply = 'planet', proxy = true, from = { nauvis = true }, to = {}, items = { { name = 'stone-brick', min = 200 } } },
    }
    storage.v2[1] = { filters = records, sections = {} }
    local list = indexed(subject)
    dispatcher.index(subject)
    dispatcher.pass(list, 5990)
    assert_false(hold.active)
    for i = 1, 12 do
      local loc = 'ahead-' .. i
      local cargo, items = {}, {}
      for j = 1, dispatcher.MAX_PODS do cargo[MANY[j]], items[j] = 100, { name = MANY[j], min = 10 } end
      local donor = platform(#list + 1, hub(cargo), loc)
      local receiver = platform(#list + 2, hub({}), loc)
      assign(donor, { kind = 'transport', source = 'planet', to = { [loc] = true }, items = items })
      assign(receiver, { kind = 'reserve', source = 'platforms', items = items })
      for _, row in ipairs(indexed(donor, receiver)) do list[#list + 1] = row end
    end
    local previous, hook = settings, filters.changed_hook
    settings = { global = { [filters.SETTING] = { value = true } } }
    filters.changed_hook = dispatcher.index
    local ok, id = pcall(filters.patch, subject, 1, { from = { vulcanus = true } })
    filters.changed_hook, settings = hook, previous
    assert(ok, id)
    assert_eq(id, 1)
    local reads = subject.hub.stock_reads
    for tick = 6010, 6100, 10 do dispatcher.pass(list, tick) end
    assert_eq({ #created, subject.hub.stock_reads }, { 10 * dispatcher.MAX_PODS, reads })
    assert_false(hold.active, 'An unrelated edit may not close stone while awaiting a visit to Nauvis')
    assert_nil(records[3].collectors)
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
    shared_receiver(receiver, 60, 40, 20)
    receiver.hub.in_transit = {{ name = IRON, quality = 'normal', count = 20 }}
    silo.transitional_request_target = receiver
    dispatcher.pass(list, 130)
    assert_eq({ #created, cargo_of(created[2]), searches, loads }, { 2, 20, 1, 3 },
      'The same pair in three slots uses the station reservation, the loading rocket and its robots once each')
    dispatcher.pass(list, 140)
    assert_eq(#created, 2)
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
