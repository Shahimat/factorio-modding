-- Pod intake feasibility for the assignment design (specs/orbital-assignment-logic.md;
-- entity orbital-logistics, assignment_scheme): a hub with assignments —
-- providing flag off — receives mod pods in the states its sections put it
-- in, the race between a pod and a rocket for one deficit is timed, and the
-- hub-to-pad drop is timed with and without a lock raised mid-drop. Ordinary
-- map, vanilla only: the mod is not loaded. Observations are
-- DEPOT_OBSERVATION lines; design-critical expectations are checks.
local fixture = require("probe-fixture")

local scenario = {
  name = "orbital-depot-intake", actions = {},
  capture = {before = 120, after = 7600}, result_at = 7000
}
local ITEM = "iron-plate"
local ARM_AT, DEFICIT_AT = 200, 400
local LOCK_AFTER_POD = 10
local DELAYS = {10, 60, 180, 300, 600}
local cases, by_silo, by_force, by_hub = {}, {}, {}, {}
local age = 0

local function observe(case, kind, value)
  log("DEPOT_OBSERVATION " .. case.name .. " | " .. kind .. " | " .. helpers.table_to_json(value))
end

local function section(entity, label, slots, active)
  local result = assert(entity.get_logistic_sections().add_section(label))
  for index, slot in ipairs(slots) do
    result.set_slot(index, {
      value = {type = "item", name = ITEM, quality = "normal", comparator = "="},
      min = slot.min, request_from = slot.from, import_from = slot.import_from
    })
  end
  result.active = active ~= false
  return result
end

local function fresh_hub(force, name)
  local hub = fixture.platform(force, name)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if sections.get_section(index).is_manual then sections.remove_section(index) end
  end
  hub.get_inventory(defines.inventory.hub_main).clear()
  return hub
end

local function new_case(name, with_cell)
  local force = game.create_force("depot-intake-" .. (#cases + 1))
  force.research_all_technologies()
  local case = {
    name = name, force = force, launches = 0, first_launch_tick = nil, incoming_max = 0,
    pods_out = 0, pods_out_tick = nil, lock_tick = nil, pods_after_lock = 0, deliveries = 0,
    drained = 0, sent = 0, incoming_after_send = nil, plans = {}
  }
  case.hub = fresh_hub(force, name)
  case.donor = fresh_hub(force, name .. " donor")
  assert(case.donor.insert{name = ITEM, count = 1000} == 1000)
  -- The donor keeps its stock from the pad of the case: only the probe
  -- moves items out of it.
  section(case.donor, "pad guard", {{min = 0, from = "planet", import_from = "nauvis"}}, true)
  if with_cell then
    case.cell = fixture.planet_cell(force, #cases + 1)
    by_silo[case.cell.silo.unit_number] = case
  end
  cases[#cases + 1] = case
  by_force[force.index] = case
  by_hub[case.hub.unit_number] = case
  return case
end

local function stock(case, amount)
  assert(case.hub.insert{name = ITEM, count = amount} == amount, case.name .. ": fixture stock did not fit")
end

--- One real pod from the donor with exactly `count` items, as the dispatcher
--- will send it: create, transfer physical stacks, assign the destination.
local function send(case, count)
  local pod = assert(case.donor.create_cargo_pod(), case.name .. ": no free donor hatch")
  local cargo = pod.get_inventory(defines.inventory.cargo_unit)
  local origin = fixture.inventory(case.donor)
  local moved, slot = 0, 1
  for index = 1, #origin do
    local stack = origin[index]
    if stack.valid_for_read and stack.name == ITEM and stack.quality.name == "normal" then
      while slot <= #cargo and moved < count and stack.valid_for_read do
        local before = stack.count
        cargo[slot].transfer_stack(stack, count - moved)
        moved = moved + before - (stack.valid_for_read and stack.count or 0)
        if moved < count then slot = slot + 1 end
      end
    end
    if moved >= count or slot > #cargo then break end
  end
  assert(moved == count, case.name .. ": fixture stock did not fit the pod")
  pod.cargo_pod_destination = {
    type = defines.cargo_destination.station, station = case.hub, transform_launch_products = false
  }
  case.sent = case.sent + count
  case.pod_at_tick = age
  -- The in-transit reservation is read in the same tick as the assignment.
  case.incoming_after_send = fixture.incoming(case.hub)
  case.pod = pod
end

local function build()
  local p1 = new_case("lock, flag off, no request", false)
  section(p1.hub, "hold", {{min = 0, from = "all"}}, true)
  p1.plans[ARM_AT] = function(c) send(c, 200) end

  local p2 = new_case("active planet request", false)
  section(p2.hub, "req", {{min = 1000, from = "planet", import_from = "nauvis"}}, true)
  p2.plans[ARM_AT] = function(c) send(c, 300) end

  for _, delay in ipairs(DELAYS) do
    local case = new_case("race pod after " .. delay, true)
    case.delay = delay
    section(case.hub, "req", {{min = 1000, from = "planet", import_from = "nauvis"}}, true)
    stock(case, 1000)
    case.plans[DEFICIT_AT] = function(c)
      c.deficit = fixture.inventory(c.hub).remove{name = ITEM, count = 800}
    end
    case.plans[DEFICIT_AT + delay] = function(c) send(c, 800) end
  end

  for _, locked in ipairs({false, true}) do
    local case = new_case(locked and "pad drop with a raised lock" or "pad drop", true)
    stock(case, 300)
    local demand = section(case.cell.pad, "planet request", {{min = 100}}, false)
    case.plans[DEFICIT_AT] = function(c) demand.active = true; c.demand_at = age end
    case.lock_on_first_pod = locked
    case.drain = true
  end
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Pod intake feasibility for the assignment design", ignored_by_interaction = true}.location = {16, 16}
  script.on_event(defines.events.on_rocket_launch_ordered, function(event)
    local case = event.rocket_silo and by_silo[event.rocket_silo.unit_number]
    if not case then return end
    case.launches = case.launches + 1
    case.first_launch_tick = case.first_launch_tick or age
  end)
  script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
    local origin = event.cargo_pod.cargo_pod_origin
    local case = origin and origin.valid and by_hub[origin.unit_number]
    if not case then return end
    case.pods_out = case.pods_out + 1
    case.pods_out_tick = case.pods_out_tick or age
    if case.lock_tick and age > case.lock_tick then case.pods_after_lock = case.pods_after_lock + 1 end
  end)
  script.on_event(defines.events.on_cargo_pod_delivered_cargo, function(event)
    local case = by_force[event.cargo_pod.force.index]
    if case then case.deliveries = case.deliveries + 1 end
  end)
  build()
end

function scenario.update(tick)
  age = tick
  for _, case in ipairs(cases) do
    local plan = case.plans[tick]
    if plan then plan(case) end
    if case.lock_on_first_pod and case.pods_out_tick and not case.lock_tick and tick >= case.pods_out_tick + LOCK_AFTER_POD then
      section(case.hub, "hold", {{min = 0, from = "all"}}, true)
      case.lock_tick = tick
    end
    local incoming = fixture.incoming(case.hub)
    if incoming > case.incoming_max then case.incoming_max = incoming end
    if case.drain and case.cell then
      local pad = fixture.inventory(case.cell.pad)
      local on_pad = pad.get_item_count(ITEM)
      if on_pad > 0 then case.drained = case.drained + pad.remove{name = ITEM, count = on_pad} end
    end
  end
end

function scenario.checks()
  local checks = {}
  local function check(case, name, expected, actual)
    checks[#checks + 1] = {name = case.name .. ": " .. name, expected = expected, actual = actual}
  end
  for _, case in ipairs(cases) do
    local s = {
      hub = fixture.count(case.hub), donor = fixture.count(case.donor), sent = case.sent,
      incoming_after_send = case.incoming_after_send, incoming_max = case.incoming_max,
      launches = case.launches, first_launch_tick = case.first_launch_tick, deficit = case.deficit,
      pods_out = case.pods_out, pods_out_tick = case.pods_out_tick, lock_tick = case.lock_tick,
      pods_after_lock = case.pods_after_lock, deliveries = case.deliveries, drained = case.drained
    }
    observe(case, "state", s)
    if case.name == "lock, flag off, no request" then
      check(case, "pod delivered under the lock with the flag off", 200, s.hub)
      check(case, "pod registered as in transit in the tick of the assignment", 200, s.incoming_after_send)
      check(case, "no rocket without a request", 0, s.launches)
    elseif case.name == "active planet request" then
      check(case, "pod delivered under an active planet request", 300, s.hub)
      check(case, "pod registered as in transit in the tick of the assignment", 300, s.incoming_after_send)
    elseif case.name == "pad drop" then
      check(case, "pad took the hub stock", 300, s.drained)
      check(case, "the drop started after the pad asked", true, s.pods_out_tick ~= nil and s.pods_out_tick >= DEFICIT_AT)
    elseif case.name == "pad drop with a raised lock" then
      check(case, "no new drop starts after the lock is raised", 0, s.pods_after_lock)
    end
    if case.deficit then
      observe(case, "race", {deficit_at = DEFICIT_AT, pod_at = case.pod_at_tick, delay = case.delay,
        launch_after_deficit = case.first_launch_tick and case.first_launch_tick - DEFICIT_AT or nil})
    end
  end
  return checks
end

return scenario
