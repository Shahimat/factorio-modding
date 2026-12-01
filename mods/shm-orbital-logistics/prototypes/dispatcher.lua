local filters = require('prototypes.filters')
local pods = require('prototypes.pods')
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

function dispatcher.roles(entry, location)
  local takes, gives, holds = false, false, false
  local given = { any = {}, transport = {} }
  for _, filter in pairs(entry and entry.filters or {}) do
    if dispatcher.takes(filter, location) then
      takes = true
    end
    if dispatcher.gives(filter, location) then
      gives = true
      for _, entry_item in ipairs(filter.items) do
        local key = item.key_of(entry_item)
        given.any[key] = true
        if filter.kind == 'transport' then
          given.transport[key] = true
        end
      end
    end
    if dispatcher.holds_for_collectors(filter, location) then
      holds = true
    end
  end
  return takes, gives, holds, given
end

function dispatcher.wants(filter, location, contents, incoming, transported)
  local wants = {}
  if not dispatcher.takes(filter, location) then
    return wants
  end
  for _, entry_item in ipairs(filter.items) do
    local key = item.key_of(entry_item)
    if not (transported and transported[key]) then
      local short = math.max(0, (entry_item.min or 0) - (contents[key] or 0)
        - (incoming[key] or 0))
      if short > 0 then
        wants[key] = short
      end
    end
  end
  return wants
end

function dispatcher.plan(wants, donors, budget, self)
  local sends = {}
  for _, name in ipairs(sorted_keys(wants)) do
    local need = wants[name]
    for _, donor in ipairs(donors) do
      if budget.left <= 0 or need <= 0 then
        break
      end
      local stock = donor.index ~= self and donor.items[name] and donor.stock[name] or 0
      if stock > 0 then
        local amount = math.min(need, stock)
        sends[#sends + 1] = { donor = donor.index, item = name, amount = amount }
        donor.stock[name] = stock - amount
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

local function state()
  storage.dispatch = storage.dispatch or { orbits = {}, where = {}, given = {}, seen = {}, version = {}, cursor = 0 }
  return storage.dispatch
end

local function location_of(platform)
  return filters.location_of(platform)
end

local function member(set, index, flag)
  if flag then
    set[index] = true
  else
    set[index] = nil
  end
end

local function drop(index)
  if index == nil then
    return
  end
  local st = state()
  local previous = st.where[index]
  local orbit = previous and st.orbits[previous]
  if orbit then
    orbit.takers[index] = nil
    orbit.givers[index] = nil
    orbit.holders[index] = nil
  end
  st.where[index] = nil
  st.given[index] = nil
  st.seen[index] = nil
  st.version[index] = nil
end

function dispatcher.index(platform)
  if not (platform and platform.valid) then
    return drop(platform and platform.index)
  end
  filters.locate(platform)
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid and platform.scheduled_for_deletion == 0) then
    return drop(platform.index)
  end
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry or next(entry.filters) == nil then
    return drop(platform.index)
  end
  local st = state()
  local location = location_of(platform)
  local key = location and (platform.force.name .. '/' .. location) or nil
  if key == nil then
    return drop(platform.index)
  end
  local moved = st.where[platform.index] ~= key
  local changed = st.version[platform.index] ~= entry.version
  if not (moved or changed) then
    return
  end
  if moved then
    drop(platform.index)
  end
  local takes, gives, holds, given = dispatcher.roles(entry, location)
  local orbit = st.orbits[key] or { takers = {}, givers = {}, holders = {}, cursor = 0, donors = 0 }
  st.orbits[key] = orbit
  st.where[platform.index] = key
  st.version[platform.index] = entry.version
  st.given[platform.index] = given
  member(orbit.takers, platform.index, takes)
  member(orbit.givers, platform.index, gives)
  member(orbit.holders, platform.index, holds)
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

local function read(platform, reads)
  local cached = reads[platform.index]
  if not cached then
    local contents, incoming = pods.read(filters.hub_of(platform))
    cached = { contents = contents, incoming = incoming }
    reads[platform.index] = cached
  end
  return cached
end

local lazy_stock = {
  __index = function(stock, name)
    return read(rawget(stock, 'donor'), rawget(stock, 'reads')).contents[name]
  end,
  __newindex = function(stock, name, value)
    read(rawget(stock, 'donor'), rawget(stock, 'reads')).contents[name] = value
  end,
}

local function serve(recipient, filter, wants, orbit, givers, by_index, reads, budget)
  local from_transports = filter.kind == 'depot'
  local scope = from_transports and 'transport' or 'any'
  local donors = {}
  local start = givers[1] and (orbit.donors or 0) % #givers or 0
  for offset = 0, #givers - 1 do
    local index = givers[(start + offset) % #givers + 1]
    local donor = by_index[index]
    local given = donor and state().given[index]
    local items = given and (from_transports and given.transport or given.any) or nil
    local relevant = false
    if items and index ~= recipient.index then
      for name in pairs(wants) do
        if items[name] then
          relevant = true
          break
        end
      end
    end
    if relevant then
      local cached = reads[index]
      donors[#donors + 1] = {
        index = index,
        items = items,
        stock = cached and cached.contents or setmetatable({ donor = donor, reads = reads }, lazy_stock),
      }
    end
  end
  local sends = dispatcher.plan(wants, donors, budget, recipient.index)
  if #sends == 0 then
    for name in pairs(wants) do
      orbit.dry[scope][name] = true
    end
    return 0
  end
  orbit.donors = (orbit.donors or 0) + 1
  local recipient_read = read(recipient, reads)
  local sent = 0
  for _, send in ipairs(sends) do
    local donor = by_index[send.donor]
    local donor_hub = donor and filters.hub_of(donor)
    if donor_hub and donor_hub.valid then
      local name, quality = item.split(send.item)
      local moved = pods.send(donor_hub, filters.hub_of(recipient), name, quality, send.amount, budget)
      if moved > 0 then
        sent = sent + moved
        local donor_read = read(donor, reads)
        donor_read.contents[send.item] = (donor_read.contents[send.item] or 0) - moved
        recipient_read.incoming[send.item] = (recipient_read.incoming[send.item] or 0) + moved
      end
    end
  end
  return sent
end

local function serve_platform(platform, orbit, givers, by_index, reads, budget, tick)
  local st = state()
  local location = location_of(platform)
  local entry = storage.v2[platform.index]
  if not entry then
    return
  end
  local snapshot = read(platform, reads)
  local given = st.given[platform.index]
  local demand = {}
  local dry = orbit.dry
  for _, filter in pairs(entry.filters) do
    local wants = dispatcher.wants(filter, location, snapshot.contents, snapshot.incoming, given and given.transport)
    for name in pairs(dry.any) do
      wants[name] = nil
    end
    if filter.kind == 'depot' then
      for name in pairs(dry.transport) do
        wants[name] = nil
      end
    end
    for name, short in pairs(wants) do
      demand[name] = math.max(demand[name] or 0, short)
    end
    if next(wants) and givers[1] and budget.left > 0 then
      serve(platform, filter, wants, orbit, givers, by_index, reads, budget)
    end
  end
  st.seen[platform.index] = { tick = tick, items = demand }
end

local function hold_for_collectors(orbit, by_index, tick)
  for index in pairs(orbit.holders) do
    local platform = by_index[index]
    local entry = platform and storage.v2[platform.index]
    if entry then
      local location = location_of(platform)
      local fresh = {}
      for taker in pairs(orbit.takers) do
        local seen = taker ~= index and not orbit.holders[taker] and state().seen[taker]
        if seen and tick - seen.tick <= dispatcher.FRESH_TICKS then
          for name in pairs(seen.items) do
            fresh[name] = true
          end
        end
      end
      for _, filter in pairs(entry.filters) do
        if dispatcher.holds_for_collectors(filter, location) then
          local collectors = false
          for _, entry_item in ipairs(filter.items) do
            collectors = collectors or fresh[item.key_of(entry_item)] == true
          end
          filters.set_collectors(platform, filter, collectors)
        end
      end
    end
  end
end

local function visit(orbit, by_index, reads, budget, tick)
  local takers = sorted_keys(orbit.takers)
  local givers = sorted_keys(orbit.givers)
  local visits = 0
  local start = takers[1] and (orbit.cursor or 0) % #takers or 0
  for offset = 0, #takers - 1 do
    local index = takers[(start + offset) % #takers + 1]
    local platform = by_index[index]
    visits = visits + 1
    orbit.cursor = start + offset + 1
    if platform then
      serve_platform(platform, orbit, givers, by_index, reads, budget, tick)
    end
    if budget.left <= 0 or visits >= dispatcher.MAX_VISITS then
      break
    end
  end
  hold_for_collectors(orbit, by_index, tick)
  return visits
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
  local by_index = {}
  for _, entry in ipairs(indexed or {}) do
    local platform = entry.platform
    if platform.valid then
      local hub = filters.hub_of(platform)
      if hub and hub.valid then
        by_index[entry.index] = platform
      end
    end
  end
  table.sort(keys)
  local budget = { left = dispatcher.MAX_PODS }
  local reads = {}
  local visits = 0
  local first = (st.cursor or 0) % #keys
  st.cursor = first + 1
  for offset = 0, #keys - 1 do
    local orbit = st.orbits[keys[(first + offset) % #keys + 1]]
    local meter = dispatcher.meter and dispatcher.meter('pass-visit')
    orbit.dry = { any = {}, transport = {} }
    visits = visits + visit(orbit, by_index, reads, budget, tick or game.tick)
    orbit.dry = nil
    if meter then meter() end
    if budget.left <= 0 or visits >= dispatcher.MAX_VISITS then
      break
    end
  end
end

return dispatcher
