-- Cost of script-created cargo pods on one Nauvis orbit, without the mod.
-- Engine primitives are timed the tests/ingame/perf.lua way (helpers.create_profiler)
-- on an ordinary map: one force, PLATFORMS starter platforms, odd indexes hold
-- stock (donors), even ones receive. Lua cannot read profiler numbers, so every
-- sample is one PODS_T log line; run.ts aggregates them into pods.json.
local options = require("run-options")
local fixture = require("probe-fixture")

local PLATFORMS = options.platforms or 300
local ITEM, QUALITY = "iron-plate", "normal"
local NONE = "-"
local POD_STACKS = 10
local DONOR_STOCK = 4000
local DRAIN_AT = 1000
local PASS_EVERY = 10
local WINDOW_TICKS = 3600
local SETTLE_TICKS = 1500
local BUDGETS = {6, 12, 24}
local VARIANTS = {"full", "portion", "flight"}
local PORTIONS = 6
local FLIGHT_LOW, FLIGHT_HIGH = 20, 40
local DONOR_FALLTHROUGH = 4
local COLD_AT = 60
local COLD_READ_TICKS = 30
local COLD_SCAN_TICKS = 30
local COLD_CAPACITY_TICKS = 3
local CAPACITY_CHUNK = 10
local COLD_POD_AT = 130
local COLD_POD_ROUNDS = 4
-- Two landing windows of a hub (550 ticks each): rounds never queue at a recipient.
local COLD_POD_ROUND_TICKS = 1100
local COLD_POD_DONORS = 25
local WINDOWS_AT = 4800
local FLIGHT_BUCKET = 200
local WINDOW_COUNT = #VARIANTS * #BUDGETS
local ERROR_LIMIT = 20
local REQUESTER = defines.logistic_member_index.space_platform_hub_requester

local scenario = {
  name = "orbital-depot-pods", actions = {},
  capture = {before = 30, after = WINDOWS_AT + WINDOW_COUNT * (WINDOW_TICKS + SETTLE_TICKS) + 50},
  result_at = WINDOWS_AT + WINDOW_COUNT * (WINDOW_TICKS + SETTLE_TICKS) + 10
}
local hubs, donors, recipients, portions, plan = {}, {}, {}, {}, {}
for _, variant in ipairs(VARIANTS) do
  for _, budget in ipairs(BUDGETS) do plan[#plan + 1] = {variant = variant, budget = budget} end
end
for index = 1, PORTIONS do portions[index] = {} end

local stack_size = 0
local in_flight, launched, delivered, busy_total, errors, passes = 0, 0, 0, 0, 0, 0
local flights = {}
local flight_stats = {count = 0, sum = 0, min = 0, max = 0, buckets = {}}
local facts = {}
local state = {cursor = {}, donor = 0, sending = true}
local window
local broken = false
local scan_portion = 1

-- === Helpers mirroring prototypes/depot.lua ===

local function inventory(entity)
  return entity.get_inventory(defines.inventory.hub_main)
end

local function point(entity)
  return entity.get_logistic_point(REQUESTER)
end

local function name_of(value)
  return type(value) == "string" and value or value and value.name
end

local function item_key(name, quality)
  return name .. "|" .. quality
end

local function item_split(value)
  return string.match(value, "^(.*)|([^|]*)$")
end

-- Logic of capacity() (depot.lua) unchanged: free slots minus every pending delivery.
local function capacity(entity, name, quality)
  local inv = inventory(entity)
  if not inv then return 0 end
  local partial, pending = {}, {}
  for index = 1, #inv do
    local stack = inv[index]
    if stack.valid_for_read then
      local key = item_key(stack.name, stack.quality.name)
      partial[key] = (partial[key] or 0) + math.max(0, stack.prototype.stack_size - stack.count)
    end
  end
  local requester = point(entity)
  for _, stack in pairs(requester and requester.targeted_items_deliver or {}) do
    local key = item_key(stack.name, name_of(stack.quality))
    pending[key] = (pending[key] or 0) + stack.count
  end
  local reserved = 0
  for key, amount in pairs(pending) do
    local item_name = item_split(key)
    local size = prototypes.item[item_name].stack_size
    reserved = reserved + math.ceil(math.max(0, amount - (partial[key] or 0)) / size)
  end
  local key, size = item_key(name, quality), prototypes.item[name].stack_size
  local space = math.max(0, (partial[key] or 0) - (pending[key] or 0))
    + math.max(0, inv.count_empty_stacks() - reserved) * size
  return math.min(space, inv.get_insertable_count{name = name, quality = quality})
end

-- === Timing and logging ===

local function meter()
  local profiler = helpers.create_profiler(true)
  profiler.restart()
  return profiler
end

local function stopped()
  return helpers.create_profiler(true)
end

-- A LocalisedString takes at most 20 parameters, so each field is one nested string.
local function sample(kind, variant, budget, parts)
  local line = {"", "PODS_T " .. kind .. " " .. variant .. " " .. budget}
  for _, part in ipairs(parts) do
    line[#line + 1] = {"", " " .. part[1] .. "=", part[2]}
  end
  log(line)
end

local function new_flights()
  return {count = 0, sum = 0, min = 0, max = 0, buckets = {}}
end

-- Buckets of FLIGHT_BUCKET ticks keep the log a dense JSON array.
local function note_flight(record, duration)
  record.count, record.sum = record.count + 1, record.sum + duration
  if record.count == 1 or duration < record.min then record.min = duration end
  if duration > record.max then record.max = duration end
  local bucket = math.floor(duration / FLIGHT_BUCKET) + 1
  for index = #record.buckets + 1, bucket do record.buckets[index] = 0 end
  record.buckets[bucket] = record.buckets[bucket] + 1
end

local function track(pod)
  launched = launched + 1
  in_flight = launched - delivered
  flights[pod.unit_number] = game.tick
end

local function on_delivered(event)
  delivered = delivered + 1
  in_flight = launched - delivered
  local pod = event.cargo_pod
  local unit = pod and pod.valid and pod.unit_number
  local started = unit and flights[unit]
  if not started then return end
  flights[unit] = nil
  local duration = event.tick - started
  note_flight(flight_stats, duration)
  if window then note_flight(window.flights, duration) end
end

-- === Pod primitives ===

-- Transfer loop of send() (depot.lua): moves at most `amount` into the pod.
local function transfer(pod, source, name, quality, amount)
  local cargo, origin = pod.get_inventory(defines.inventory.cargo_unit), inventory(source)
  local moved, slot, reads = 0, 1, 0
  for index = 1, #origin do
    local stack = origin[index]
    reads = reads + 1
    if stack.valid_for_read and stack.name == name and stack.quality.name == quality then
      while slot <= #cargo and moved < amount and stack.valid_for_read do
        local before = stack.count
        cargo[slot].transfer_stack(stack, amount - moved)
        local delta = before - (stack.valid_for_read and stack.count or 0)
        moved = moved + delta
        if moved >= amount then break end
        slot = slot + 1
      end
    end
    if moved >= amount or slot > #cargo then break end
  end
  if moved == 0 then pod.destroy() end
  return moved, reads
end

local function launch(pod, destination)
  pod.cargo_pod_destination = {
    type = defines.cargo_destination.station, station = destination, transform_launch_products = false
  }
end

local function maintain()
  for index = 1, #donors do
    local inv = inventory(donors[index])
    local missing = DONOR_STOCK - inv.get_item_count(ITEM)
    if missing > 0 then facts.inserted = (facts.inserted or 0) + inv.insert{name = ITEM, count = missing} end
  end
  for index = 1, #recipients do
    local inv = inventory(recipients[index])
    local count = inv.get_item_count(ITEM)
    if count >= DRAIN_AT then facts.drained = (facts.drained or 0) + inv.remove{name = ITEM, count = count} end
  end
end

local function measure_read()
  local both, contents, targeted, entries = meter(), stopped(), stopped(), 0
  for index = 1, #hubs do
    local hub = hubs[index]
    local stacks = inventory(hub).get_contents()
    local requester = point(hub)
    local pending = requester and requester.targeted_items_deliver
    entries = entries + #stacks + (pending and #pending or 0)
  end
  both.stop()
  contents.restart()
  for index = 1, #hubs do entries = entries + #inventory(hubs[index]).get_contents() end
  contents.stop()
  targeted.restart()
  for index = 1, #hubs do
    local requester = point(hubs[index])
    entries = entries + #(requester and requester.targeted_items_deliver or {})
  end
  targeted.stop()
  return both, contents, targeted, entries
end

local function scan(list)
  local profiler = meter()
  for index = 1, #list do capacity(list[index], ITEM, QUALITY) end
  profiler.stop()
  return profiler
end

-- One pod by parts on a cold orbit: create, transfer POD_STACKS stacks, destination.
local function cold_pod(source, destination)
  local total, create, transfer_meter, dest = meter(), stopped(), stopped(), stopped()
  create.restart()
  local pod = source.create_cargo_pod()
  create.stop()
  if not pod then
    total.stop()
    busy_total = busy_total + 1
    return
  end
  facts.pod_slots = facts.pod_slots or #pod.get_inventory(defines.inventory.cargo_unit)
  transfer_meter.restart()
  local moved, reads = transfer(pod, source, ITEM, QUALITY, POD_STACKS * stack_size)
  transfer_meter.stop()
  dest.restart()
  launch(pod, destination)
  dest.stop()
  total.stop()
  track(pod)
  sample("pod", NONE, NONE, {
    {"total", total}, {"create", create}, {"transfer", transfer_meter}, {"dest", dest},
    {"moved", moved}, {"reads", reads}
  })
end

local function cold_tick(tick)
  local offset = tick - COLD_AT
  if offset < COLD_READ_TICKS then
    for _ = 1, 2 do
      local both, contents, targeted, entries = measure_read()
      sample("read", NONE, NONE, {{"both", both}, {"contents", contents}, {"targeted", targeted}, {"entries", entries}})
    end
  elseif offset < COLD_READ_TICKS + COLD_SCAN_TICKS then
    local full, portion = scan(recipients), scan(portions[scan_portion])
    scan_portion = scan_portion % PORTIONS + 1
    sample("scan_full", NONE, NONE, {{"scan", full}})
    sample("scan_portion", NONE, NONE, {{"scan", portion}})
  elseif offset < COLD_READ_TICKS + COLD_SCAN_TICKS + COLD_CAPACITY_TICKS then
    local parts = {}
    for index, hub in ipairs(recipients) do
      local profiler = meter()
      capacity(hub, ITEM, QUALITY)
      profiler.stop()
      parts[#parts + 1] = {"c" .. index, profiler}
      if #parts == CAPACITY_CHUNK then
        sample("capacity", NONE, NONE, parts)
        parts = {}
      end
    end
    if #parts > 0 then sample("capacity", NONE, NONE, parts) end
  elseif tick >= COLD_POD_AT and tick < COLD_POD_AT + COLD_POD_ROUNDS * COLD_POD_ROUND_TICKS
    and (tick - COLD_POD_AT) % COLD_POD_ROUND_TICKS == 0 then
    maintain()
    local round = (tick - COLD_POD_AT) / COLD_POD_ROUND_TICKS
    for index = 1, math.min(#donors, COLD_POD_DONORS) do
      -- Three pods fill the recipient's input hatches for one landing window.
      local destination = recipients[(index - 1 + round * COLD_POD_DONORS) % #recipients + 1]
      for _ = 1, 3 do cold_pod(donors[index], destination) end
    end
  end
end

-- === Dispatcher pass ===

-- Mirrors send() (depot.lua): count, create, transfer, destination. The caller
-- has already checked capacity(). Returns the outcome and the moved amount.
local function send(meters, source, destination, space)
  meters.count.restart()
  local stock = inventory(source).get_item_count{name = ITEM, quality = QUALITY}
  meters.count.stop()
  local amount = math.min(POD_STACKS * stack_size, stock, space)
  if amount < 1 then return "empty", 0 end
  meters.create.restart()
  local pod = source.create_cargo_pod()
  meters.create.stop()
  if not pod then
    busy_total = busy_total + 1
    return "busy", 0
  end
  meters.transfer.restart()
  local moved, reads = transfer(pod, source, ITEM, QUALITY, amount)
  meters.transfer.stop()
  meters.reads = meters.reads + reads
  if moved == 0 then return "empty", 0 end
  meters.dest.restart()
  local ok = pcall(launch, pod, destination)
  meters.dest.stop()
  if not ok then
    errors = errors + 1
    log("PODS_ERROR cargo destination rejected")
    inventory(source).transfer_from_inventory(pod.get_inventory(defines.inventory.cargo_unit))
    pod.destroy()
    return "rejected", 0
  end
  track(pod)
  return "sent", moved
end

local function dispatch_pass(entry, number, read, contents, targeted, one, entries)
  local total, cap, count, create, transfer_meter, dest = meter(), stopped(), stopped(), stopped(), stopped(), stopped()
  local meters = {count = count, create = create, transfer = transfer_meter, dest = dest, reads = 0}
  local list = entry.variant == "portion" and portions[number % PORTIONS + 1] or recipients
  local size = #list
  local cursor = state.cursor[list] or 0
  local offset, pods, busy, items = 0, 0, 0, 0
  if entry.variant == "flight" and in_flight <= FLIGHT_LOW then state.sending = true end
  -- The flight variant keeps scanning while its in-flight band is closed, so an
  -- idle pass under 20-40 pods in flight is measured too.
  while offset < size and (entry.variant == "flight" or pods < entry.budget) do
    local destination = list[(cursor + offset) % size + 1]
    offset = offset + 1
    cap.restart()
    local space = capacity(destination, ITEM, QUALITY)
    cap.stop()
    if space >= 1 and (entry.variant ~= "flight" or state.sending) then
      for attempt = 1, math.min(DONOR_FALLTHROUGH, #donors) do
        local source = donors[(state.donor + attempt - 1) % #donors + 1]
        local outcome, moved = send(meters, source, destination, space)
        if outcome == "sent" then
          pods, items = pods + 1, items + moved
          state.donor = (state.donor + attempt) % #donors
          if entry.variant == "flight" and in_flight >= FLIGHT_HIGH then state.sending = false end
          break
        elseif outcome == "busy" then
          busy = busy + 1
        else
          break
        end
      end
    end
  end
  state.cursor[list] = (cursor + offset) % size
  total.stop()
  passes = passes + 1
  if window then
    window.launched, window.busy, window.visits, window.items = window.launched + pods, window.busy + busy, window.visits + offset, window.items + items
    window.reads = window.reads + meters.reads
    window.passes = window.passes + 1
    if pods == entry.budget then window.full = window.full + 1 end
    if pods == 0 then window.idle = window.idle + 1 end
    window.inflight_min = math.min(window.inflight_min, in_flight)
    window.inflight_max = math.max(window.inflight_max, in_flight)
  end
  sample("pass", entry.variant, entry.budget, {
    {"total", total}, {"cap", cap}, {"count", count}, {"create", create},
    {"transfer", transfer_meter}, {"dest", dest},
    {"read", read}, {"contents", contents}, {"targeted", targeted}, {"one", one},
    {"pods", pods}, {"busy", busy}, {"visits", offset}, {"items", items}, {"reads", meters.reads},
    {"entries", entries}, {"inflight", in_flight}
  })
end

local function begin_window(entry)
  state.cursor = {}
  state.donor, state.sending = 0, true
  window = {
    variant = entry.variant, budget = entry.budget, passes = 0, launched = 0, busy = 0, visits = 0, items = 0,
    reads = 0, full = 0, idle = 0, inflight_min = in_flight, inflight_max = in_flight, inflight_start = in_flight,
    delivered_start = delivered, flights = new_flights()
  }
end

local function window_tick(index, within)
  local entry = plan[index]
  if within == WINDOW_TICKS + SETTLE_TICKS - 1 then
    window.delivered = delivered - window.delivered_start
    window.inflight_end = in_flight
    log("PODS_WINDOW " .. helpers.table_to_json(window))
    return
  end
  if within >= WINDOW_TICKS or within % PASS_EVERY ~= 0 then return end
  local number = within / PASS_EVERY
  if number == 0 then begin_window(entry) end
  maintain()
  local read, contents, targeted, entries = measure_read()
  local one = meter()
  capacity(recipients[number % #recipients + 1], ITEM, QUALITY)
  one.stop()
  dispatch_pass(entry, number, read, contents, targeted, one, entries)
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Pod cost probe — engine primitives, no mod GUI acceptance", ignored_by_interaction = true}.location = {16, 16}
  local force = player.force
  for index = 1, PLATFORMS do
    local hub = fixture.platform(force, "pods " .. index)
    hubs[index] = hub
    if index % 2 == 1 then donors[#donors + 1] = hub else recipients[#recipients + 1] = hub end
  end
  for index, hub in ipairs(recipients) do
    local portion = portions[(index - 1) % PORTIONS + 1]
    portion[#portion + 1] = hub
  end
  stack_size = prototypes.item[ITEM].stack_size
  maintain()
  script.on_event(defines.events.on_cargo_pod_delivered_cargo, on_delivered)
  local input, output = 0, 0
  for _, hatch in pairs(donors[1].cargo_hatches) do
    if hatch.is_input_compatible then input = input + 1 end
    if hatch.is_output_compatible then output = output + 1 end
  end
  facts = {
    platforms = PLATFORMS, donors = #donors, recipients = #recipients, hub_slots = #inventory(donors[1]),
    hub_empty = inventory(donors[1]).count_empty_stacks(), input_hatches = input, output_hatches = output,
    stack_size = stack_size, version = helpers.game_version, pod_stack_limit = POD_STACKS,
    donor_stock = DONOR_STOCK, drain_at = DRAIN_AT
  }
  log("PODS_FACTS " .. helpers.table_to_json(facts))
end

function scenario.update(age)
  local tick = age - 1
  if broken then return end
  local ok, message = pcall(function()
    if tick < COLD_AT then return end
    if tick < WINDOWS_AT then
      cold_tick(tick)
    elseif tick < WINDOWS_AT + WINDOW_COUNT * (WINDOW_TICKS + SETTLE_TICKS) then
      local offset = tick - WINDOWS_AT
      window_tick(math.floor(offset / (WINDOW_TICKS + SETTLE_TICKS)) + 1, offset % (WINDOW_TICKS + SETTLE_TICKS))
    end
  end)
  if not ok then
    errors = errors + 1
    log("PODS_ERROR tick " .. tick .. " " .. tostring(message))
    if errors >= ERROR_LIMIT then
      broken = true
      log("PODS_ERROR probe stopped after " .. errors .. " failed ticks")
    end
  end
end

function scenario.checks()
  facts.launched, facts.delivered, facts.in_flight = launched, delivered, in_flight
  facts.busy_creates, facts.errors, facts.passes = busy_total, errors, passes
  facts.flights = flight_stats
  facts.final_tick = game.tick
  log("PODS_FACTS " .. helpers.table_to_json(facts))
  return {
    {name = "platforms created", expected = PLATFORMS, actual = #hubs},
    {name = "dispatcher passes measured", expected = WINDOW_COUNT * WINDOW_TICKS / PASS_EVERY, actual = passes},
    {name = "probe errors", expected = 0, actual = errors},
    {name = "every launched pod delivered", expected = launched, actual = delivered}
  }
end

return scenario
