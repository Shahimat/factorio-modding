local EMPTY = {}
local filters = require('prototypes.filters')
local pods = require('prototypes.pods')
local planet_supply = require('prototypes.planet_supply')
local item = require('prototypes.item')

local dispatcher = {}

dispatcher.MAX_PODS = 6
dispatcher.MAX_VISITS = 25
dispatcher.FRESH_TICKS = 120

dispatcher.meter = nil

local function sorted_keys(set)
  local keys = {}
  for key in pairs(set or {}) do
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

function dispatcher.takes(filter, location)
  return filters.takes_pods(filter, location)
end

function dispatcher.gives(filter, location)
  if filter.kind == 'transport' then
    return filters.transport_gives(filter, location)
  end
  return filter.kind == 'depot' and filter.proxy == true and filters.working(filter, location)
end

function dispatcher.holds_for_collectors(filter, location)
  return filter.kind == 'depot' and filter.proxy == true and filter.supply == 'planet'
    and filters.working(filter, location)
end

local function roles(assignments, location)
  local takes, gives, holds = false, false, false
  local given = { any = {}, transport = {}, collectors = {}, can_collect = false, requests = {} }
  for _, filter in pairs(assignments) do
    local taking = dispatcher.takes(filter, location)
    local giving = dispatcher.gives(filter, location)
    local collecting = taking and not giving and filter.kind ~= 'depot'
    if collecting then given.can_collect = true end
    local items = filters.physical_items(filter)
    if #items > 0 then
      if taking then takes = true end
      if giving then
        gives = true
        for _, entry_item in ipairs(items) do
          local key = item.key_of(entry_item)
          given.any[key] = true
          if filter.kind == 'transport' then
            given.transport[key] = true
            given.collectors[key] = nil
          end
        end
      end
      if taking and (filter.kind == 'depot' or collecting) then
        local quotas = {}
        for _, entry in ipairs(items) do
          local key = item.key_of(entry)
          if (entry.min or 0) > 0 then
            quotas[key] = entry.min
            if collecting and not given.transport[key] then given.collectors[key] = true end
          end
        end
        if next(quotas) then given.requests[#given.requests + 1] = { quotas = quotas, depot = filter.kind == 'depot' } end
      end
      if dispatcher.holds_for_collectors(filter, location) then holds = true end
    end
  end
  return takes, gives, holds, given
end

function dispatcher.roles(entry, location)
  return roles(entry and entry.filters or {}, location)
end

local function shortage(key, minimum, contents, incoming, transported)
  if not (transported and transported[key]) then
    local missing = minimum - (contents[key] or 0) - (incoming[key] or 0)
    if missing > 0 then return missing end
  end
end

function dispatcher.wants(filter, location, contents, incoming, transported)
  local wants = {}
  if not dispatcher.takes(filter, location) then
    return wants
  end
  for _, entry_item in ipairs(filters.physical_items(filter)) do
    local key = item.key_of(entry_item)
    wants[key] = shortage(key, entry_item.min or 0, contents, incoming, transported)
  end
  return wants
end

local function plan(wants, donor_count, budget, offer)
  local sends = {}
  for _, name in ipairs(sorted_keys(wants)) do
    local need = wants[name]
    for i = 1, donor_count do
      if budget.left <= 0 or need <= 0 then
        break
      end
      local index, stock, reserve = offer(i, name)
      if stock and stock > 0 then
        local amount = math.min(need, stock)
        sends[#sends + 1] = { donor = index, item = name, amount = amount }
        if reserve then reserve[name] = stock - amount end
        need = need - amount
        budget.left = budget.left - 1
      end
    end
    if budget.left <= 0 then
      break
    end
  end
  return sends
end

function dispatcher.plan(wants, donors, budget, self)
  return plan(wants, #donors, budget, function(i, key)
    local donor = donors[i]
    if donor.index ~= self and donor.items[key] then return donor.index, donor.stock[key], donor.stock end
  end)
end

local function state()
  storage.dispatch = storage.dispatch or { orbits = {}, where = {}, given = {}, seen = {}, version = {}, cursor = 0 }
  return storage.dispatch
end

local function location_of(platform)
  return filters.location_of(platform)
end

local function member(set, index, flag)
  if (set[index] == true) == flag then return false end
  set[index] = flag or nil
  return true
end

local function drop(index)
  if index == nil then
    return
  end
  local st = state()
  local previous = st.where[index]
  local orbit = previous and st.orbits[previous]
  if orbit then
    if member(orbit.takers, index, false) then orbit.taker_order = nil end
    if member(orbit.givers, index, false) then orbit.giver_order = nil end
    orbit.holders[index] = nil
    if orbit.members then orbit.members[index] = nil end
  end
  st.where[index] = nil
  st.given[index] = nil
  st.seen[index] = nil
  st.version[index] = nil
end

local function include_demand(demand, eligible, seen, tick)
  local items = eligible
  if seen then
    if tick - seen.tick > dispatcher.FRESH_TICKS then return end
    items = seen.items
  end
  for key in pairs(items or EMPTY) do demand[key] = true end
end

local function unknown_demand(st, index, platform)
  local given = st.given[index]
  return not given or given.can_collect ~= false or st.version[index] ~= filters.version(platform)
end

local function demand_at_holder(st, orbit, holder_index)
  local demand, pending = {}, filters.pending_group_updates()
  for index in pairs(pending and orbit.members or orbit.takers) do
    if index ~= holder_index then
      local waiting = pending and pending[index]
      if waiting then
        if waiting.valid and unknown_demand(st, index, waiting) then return nil end
      else
        local given = st.given[index]
        if given and given.can_collect and filters.indexed_platform(index) then
          include_demand(demand, given.collectors, st.seen[index], game.tick)
        end
      end
    end
  end
  return demand
end

local function protect_depot(platform, location, demand, raise_only)
  for _, filter in filters.each(platform) do
    if dispatcher.holds_for_collectors(filter, location) then
      local needed = false
      for _, entry in ipairs(filters.physical_items(filter)) do
        if not demand or demand[item.key_of(entry)] then
          needed = true
          break
        end
      end
      if needed or not raise_only then filters.set_collectors(platform, filter, needed) end
    end
  end
end

function dispatcher.index(platform)
  if not (platform and platform.valid) then
    return drop(platform and platform.index)
  end
  local index = platform.index
  local hub = filters.locate(platform)
  if not (hub and hub.valid and platform.scheduled_for_deletion == 0) then
    return drop(index)
  end
  local version = filters.version(platform)
  if version == nil then
    return drop(index)
  end
  local st = state()
  local location = location_of(platform)
  local key = location and (platform.force.name .. '/' .. location) or nil
  if key == nil then
    return drop(index)
  end
  local moved = st.where[index] ~= key
  local changed = st.version[index] ~= version
  local indexed = st.given[index]
  local orbit = st.orbits[key]
  if not (moved or changed) and indexed and indexed.requests and orbit and orbit.members and orbit.members[index] then
    return
  end
  if moved then
    drop(index)
  end
  local takes, gives, holds, given = roles(filters.list(platform), location)
  orbit = orbit or { takers = {}, givers = {}, holders = {}, cursor = 0, donors = 0 }
  orbit.members = orbit.members or {}
  orbit.members[index] = true
  st.orbits[key] = orbit
  st.where[index] = key
  st.version[index] = version
  st.given[index] = given
  st.seen[index] = nil
  if member(orbit.takers, index, takes) then orbit.taker_order = nil end
  if member(orbit.givers, index, gives) then orbit.giver_order = nil end
  member(orbit.holders, index, holds)
  if holds then
    protect_depot(platform, location, demand_at_holder(st, orbit, index), false)
  end
  if next(given.collectors) then
    for holder_id in pairs(orbit.holders) do
      if holder_id ~= index then
        local holder = filters.indexed_platform(holder_id)
        if holder then protect_depot(holder, location, given.collectors, true) end
      end
    end
  end
end

function dispatcher.prune(alive)
  local st = state()
  for index in pairs(st.where) do
    if not alive[index] then
      drop(index)
    end
  end
end

function dispatcher.reset()
  storage.dispatch = nil
end

local function live_hub(platform)
  local hub = platform and filters.hub_of(platform)
  return hub and hub.valid and hub
end

local function read(platform, index, reads)
  local cached = reads[index]
  if cached == nil then
    local hub = live_hub(platform)
    cached = hub and { hub = hub, contents = pods.contents(hub) } or false
    reads[index] = cached
  end
  return cached
end

local function serve(recipient, snapshot, scope, wants, orbit, givers, by_index, given, reads, budget)
  local start = (orbit.donors or 0) % #givers
  local sends = plan(wants, #givers, budget, function(i, key)
    local index = givers[(start + i - 1) % #givers + 1]
    local offer = given[index]
    if index ~= recipient and offer and offer[scope][key] then
      local donor = read(by_index[index], index, reads)
      if donor then return index, donor.contents[key] end
    end
  end)
  if #sends == 0 then
    for name in pairs(wants) do
      orbit.dry[scope][name] = true
    end
    return
  end
  orbit.donors = (orbit.donors or 0) + 1
  for _, send in ipairs(sends) do
    local donor = reads[send.donor]
    local name, quality = item.split(send.item)
    local moved = pods.send(donor.hub, snapshot.hub, name, quality, send.amount, snapshot.incoming)
    if moved > 0 then
      donor.contents[send.item] = donor.contents[send.item] - moved
      snapshot.incoming[send.item] = (snapshot.incoming[send.item] or 0) + moved
    end
  end
end

local function request_shortages(quotas, snapshot, transported)
  local wants
  for key, minimum in pairs(quotas) do
    local short = shortage(key, minimum, snapshot.contents, snapshot.incoming, transported)
    if short then
      wants = wants or {}
      wants[key] = short
    end
  end
  return wants
end

local function serve_platform(index, platform, orbit, givers, by_index, st, reads, budget, tick)
  if not (platform and platform.valid and filters.managed(platform)) then return false end
  local given = st.given[index]
  if not (given and given.requests) then
    dispatcher.index(platform)
    given = st.given[index]
    if not given or st.orbits[st.where[index]] ~= orbit then return false end
  end
  local snapshot = read(platform, index, reads)
  if not snapshot then return false end
  snapshot.incoming = snapshot.incoming or pods.station_incoming(snapshot.hub)
  local demand
  local dry = orbit.dry
  for _, request in ipairs(given.requests) do
    local wants = request_shortages(request.quotas, snapshot, given.transport)
    if wants and not snapshot.checked_loading then
      snapshot.checked_loading = true
      if planet_supply.add_loading(snapshot.incoming, platform, location_of(platform), reads.planet_supplies) then
        wants = request_shortages(request.quotas, snapshot, given.transport)
      end
    end
    if wants then
      for key, short in pairs(wants) do
        if given.collectors[key] then
          demand = demand or {}
          demand[key] = short
        end
        if dry.any[key] or request.depot and dry.transport[key] then wants[key] = nil end
      end
      if budget.left > 0 and next(wants) then
        serve(index, snapshot, request.depot and 'transport' or 'any', wants, orbit, givers, by_index, st.given, reads, budget)
      end
    end
  end
  local seen = st.seen[index] or {}
  seen.tick, seen.items = tick, demand or EMPTY
  st.seen[index] = seen
  return true
end

local function hold_for_collectors(orbit, by_index, tick, incomplete_demand)
  if not next(orbit.holders) then return end
  local fresh, st = {}, state()
  for index in pairs(orbit.takers) do
    local given = st.given[index]
    if given and given.can_collect and live_hub(by_index[index]) then
      include_demand(fresh, given.collectors, st.seen[index], tick)
    end
  end
  for index in pairs(orbit.holders) do
    local platform = by_index[index]
    if live_hub(platform) and filters.managed(platform) then
      protect_depot(platform, location_of(platform), fresh, incomplete_demand)
    end
  end
end

local function available_members(order, by_index)
  local ready = {}
  for _, index in ipairs(order) do
    if by_index[index] then ready[#ready + 1] = index end
  end
  return ready
end

local function visit(orbit, by_index, subset, st, reads, budget, tick, incomplete_demand)
  orbit.giver_order = orbit.giver_order or sorted_keys(orbit.givers)
  orbit.taker_order = orbit.taker_order or sorted_keys(orbit.takers)
  local givers, takers = orbit.giver_order, orbit.taker_order
  if subset then
    givers, takers = available_members(givers, by_index), available_members(takers, by_index)
  end
  local live_giver = false
  for _, index in ipairs(givers) do
    if live_hub(by_index[index]) then live_giver = true break end
  end
  if not live_giver then return end
  local start = takers[1] and (orbit.cursor or 0) % #takers or 0
  for offset = 0, #takers - 1 do
    local index = takers[(start + offset) % #takers + 1]
    orbit.cursor = start + offset + 1
    if serve_platform(index, by_index[index], orbit, givers, by_index, st, reads, budget, tick) then
      budget.visits = budget.visits - 1
      if budget.visits == 0 or budget.left == 0 then break end
    end
  end
  hold_for_collectors(orbit, by_index, tick, incomplete_demand)
end

local function available_platforms(indexed, st)
  local all = indexed and indexed.by_index
  local subset = not all
  if not all then
    all = {}
    for _, row in ipairs(indexed or EMPTY) do all[row.index] = row.platform end
  end
  local pending = filters.pending_group_updates()
  if not pending then return all, EMPTY, subset end
  local ready, incomplete = {}, {}
  for index, platform in pairs(all) do
    if not pending[index] then
      ready[index] = platform
    elseif platform.valid and st.where[index] and unknown_demand(st, index, platform) then
      incomplete[st.where[index]] = true
    end
  end
  return ready, incomplete, true
end

function dispatcher.pass(indexed, tick)
  pods.settle_pending()
  local st = state()
  local keys = {}
  for key, orbit in pairs(st.orbits) do
    if next(orbit.takers) and (next(orbit.givers) or next(orbit.holders)) then
      keys[#keys + 1] = key
    end
  end
  if #keys == 0 then
    return
  end
  local by_index, incomplete_demand, subset = available_platforms(indexed, st)
  table.sort(keys)
  local budget = { left = dispatcher.MAX_PODS, visits = dispatcher.MAX_VISITS }
  local reads = { planet_supplies = {} }
  local first = (st.cursor or 0) % #keys
  st.cursor = first + 1
  for offset = 0, #keys - 1 do
    local key = keys[(first + offset) % #keys + 1]
    local orbit = st.orbits[key]
    local meter = dispatcher.meter and dispatcher.meter('pass-visit')
    orbit.dry = { any = {}, transport = {} }
    visit(orbit, by_index, subset, st, reads, budget, tick or game.tick, incomplete_demand[key])
    orbit.dry = nil
    if meter then meter() end
    if budget.left <= 0 or budget.visits <= 0 then
      break
    end
  end
end

return dispatcher
