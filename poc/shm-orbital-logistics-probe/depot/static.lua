-- Static-section feasibility for the assignment design
-- (specs/orbital-assignment-logic.md; entity orbital-logistics,
-- assignment_scheme). A planet request with import_from and a pad lock,
-- switched only by section activity, against the rules of the reserve, the
-- transport and the depot. Ordinary map, vanilla only: the mod is not
-- loaded. Every case is one force with its own hub, neighbour and planet
-- cell on Nauvis. "Another orbit" is emulated by switching the sections a
-- platform switches there and by an import_from of another planet: a hub
-- with a Vulcanus request standing over Nauvis behaves like a platform
-- away from its source planet. Observations are DEPOT_OBSERVATION lines;
-- design-critical expectations are checks, exploratory cases only log.
local fixture = require("probe-fixture")

local scenario = {
  name = "orbital-depot-static", actions = {},
  capture = {before = 120, after = 10600}, result_at = 10000
}
local ITEM = "iron-plate"
local SWITCH_AT, SECOND_AT = 4500, 7000
local SECTION_CAP, SLOT_CAP = 500, 5000
local NEVER = 1e9
local cases, by_silo, by_force = {}, {}, {}
local age = 0

local function observe(case, kind, value)
  log("DEPOT_OBSERVATION " .. case.name .. " | " .. kind .. " | " .. helpers.table_to_json(value))
end

local function section(entity, label, slots, active)
  local result = assert(entity.get_logistic_sections().add_section(label))
  for index, slot in ipairs(slots) do
    result.set_slot(index, {
      value = {type = "item", name = slot.name or ITEM, quality = "normal", comparator = "="},
      min = slot.min, request_from = slot.from, import_from = slot.import_from,
      minimum_delivery_count = slot.minimum_delivery_count
    })
  end
  result.active = active ~= false
  return result
end

local function request(hub, label, import_from, minimum, active, minimum_delivery_count)
  return section(hub, label, {
    {min = minimum, from = "planet", import_from = import_from, minimum_delivery_count = minimum_delivery_count}
  }, active)
end

local function hold(hub, active)
  return section(hub, "hold", {{min = 0, from = "all"}}, active)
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

local function new_case(name, with_cell, silos)
  local force = game.create_force("depot-static-" .. (#cases + 1))
  force.research_all_technologies()
  local case = {
    name = name, force = force, launches = 0, first_launch_tick = nil, launch_cargo = 0,
    deliveries = 0, drained = 0, drained_at_switch = nil, pad_at_switch = nil, hub_at_switch = nil,
    pad_seen_tick = nil, hub_seen_tick = nil, incoming_max = 0
  }
  case.hub = fresh_hub(force, name)
  if with_cell then
    case.cell = fixture.planet_cell(force, #cases + 1)
    by_silo[case.cell.silo.unit_number] = case
    for _ = 2, silos or 1 do
      local second = assert(case.cell.silo.surface.create_entity{
        name = "rocket-silo", force = force,
        position = {x = case.cell.silo.position.x, y = case.cell.silo.position.y + 14}
      })
      second.use_transitional_requests = true
      second.rocket_parts = second.prototype.rocket_parts_required
      second.destructible = false
      by_silo[second.unit_number] = case
    end
  end
  cases[#cases + 1] = case
  by_force[force.index] = case
  return case
end

local function stock(case, amount)
  assert(case.hub.insert{name = ITEM, count = amount} == amount, case.name .. ": fixture stock did not fit")
end

local function neighbour(case)
  case.neighbour = fresh_hub(case.force, case.name .. " neighbour")
  case.neighbour.providing_to_other_platforms = true
  assert(case.neighbour.insert{name = ITEM, count = 1000} == 1000)
  -- The neighbour keeps its stock from the pad: only a native platform
  -- top-up of the case hub may take from it.
  section(case.neighbour, "pad guard", {{min = 0, from = "planet", import_from = "nauvis"}}, true)
end

--- The local pad asks for `amount`; `drain` keeps the demand open so the
--- hub can be emptied drop by drop.
local function demand(case, amount, drain)
  section(case.cell.pad, "planet request", {{min = amount}}, true)
  case.drain = drain
end

local function snapshot(case)
  if case.cell then case.pad_at_switch = fixture.count(case.cell.pad) end
  case.hub_at_switch = fixture.count(case.hub)
end

local function build()
  local limits = new_case("limits", false)
  local sections = limits.hub.get_logistic_sections()
  -- A section keeps one filter per item: a second slot with the same item is
  -- silently dropped (engine-space-platforms, V-14b), so every slot takes
  -- its own item.
  local items = {}
  for name in pairs(prototypes.item) do items[#items + 1] = name end
  table.sort(items)
  local function try_slot(target, index)
    local ok, taken = pcall(function()
      target.set_slot(index, {value = {type = "item", name = items[index], quality = "normal", comparator = "="}, min = 1})
      local slot = target.get_slot(index)
      return slot ~= nil and slot.value ~= nil
    end)
    return ok and taken or false
  end
  local function fill(target)
    if not target then return 0 end
    local filled = 0
    for index = 1, math.min(SLOT_CAP, #items) do
      if not try_slot(target, index) then break end
      filled = index
    end
    return filled
  end
  limits.slots_first = fill(sections.add_section("slots 1"))
  limits.slots_second = fill(sections.add_section("slots 2"))
  limits.items = #items
  local count = 0
  while count < SECTION_CAP and sections.add_section("limit " .. count) do count = count + 1 end
  limits.section_limit = count + (limits.slots_first > 0 and 1 or 0) + (limits.slots_second > 0 and 1 or 0)

  local r1 = new_case("reserve at source", true)
  r1.req = request(r1.hub, "req", "nauvis", 200, true)
  r1.hold = hold(r1.hub, false)
  neighbour(r1)
  demand(r1, 100, false)

  local r2 = new_case("reserve elsewhere", true)
  r2.hold = hold(r2.hub, true)
  stock(r2, 100)
  r2.req_v = request(r2.hub, "req vulcanus", "vulcanus", 200, false)
  r2.req_n = request(r2.hub, "req nauvis", "nauvis", 200, false)
  neighbour(r2)
  demand(r2, 100, false)
  r2.switch = function(c) snapshot(c); c.hold.active = false; c.req_n.active = true end

  local t1 = new_case("transport at destination", true)
  t1.req = request(t1.hub, "req", "vulcanus", 200, true)
  t1.hold = hold(t1.hub, false)
  stock(t1, 100)
  demand(t1, 100, false)
  t1.switch = function(c) snapshot(c); c.req.active = false; c.hold.active = true; stock(c, 300) end

  local t2 = new_case("transport both lists", true)
  t2.req = request(t2.hub, "req", "nauvis", 400, true)
  t2.hold = hold(t2.hub, false)
  demand(t2, 50, true)
  t2.switch = function(c) snapshot(c); c.drained_at_switch = c.drained; c.req.active = false end

  local x1 = new_case("lock next to request of another planet", true)
  x1.req = request(x1.hub, "req", "vulcanus", 200, true)
  x1.hold = hold(x1.hub, true)
  neighbour(x1)
  demand(x1, 100, false)

  local x3 = new_case("lock next to request without import", true)
  x3.req = request(x3.hub, "req", nil, 200, true)
  x3.hold = hold(x3.hub, true)
  neighbour(x3)
  demand(x3, 100, false)

  local d1 = new_case("depot from planet", true, 2)
  d1.req = request(d1.hub, "req", "nauvis", 200, true)
  d1.hold = hold(d1.hub, false)
  demand(d1, 100, false)
  d1.switch = function(c)
    snapshot(c)
    local on_hub = fixture.count(c.hub)
    c.taken = on_hub > 100 and fixture.inventory(c.hub).remove{name = ITEM, count = on_hub - 100} or 0
  end
  d1.second = function(c) c.req.active = false; c.hold.active = true end

  local d2 = new_case("depot from platforms", true)
  d2.hold = hold(d2.hub, false)
  stock(d2, 100)
  demand(d2, 100, false)
  d2.switch = function(c) snapshot(c); c.hold.active = true; stock(c, 300) end

  local f = new_case("provider point disabled", true)
  stock(f, 100)
  demand(f, 100, false)
  f.point = assert(f.hub.get_logistic_point(defines.logistic_member_index.space_platform_hub_provider),
    "Hub has no provider logistic point")
  f.point.enabled = false
  f.switch = function(c) snapshot(c); c.point.enabled = true end

  local m = new_case("minimum delivery count 1001", true)
  m.req = request(m.hub, "req", "nauvis", 200, true, 1001)

  local pc = new_case("rocket control", true)
  pc.req = request(pc.hub, "req", "nauvis", 200, true)
end

local function sample(case)
  if not case.cell then return end
  local hub_count = fixture.count(case.hub)
  if hub_count > 0 and not case.hub_seen_tick then case.hub_seen_tick = age end
  local incoming = fixture.incoming(case.hub)
  if incoming > case.incoming_max then case.incoming_max = incoming end
  if incoming > 0 and not case.incoming_tick then case.incoming_tick = age end
  local pad = fixture.inventory(case.cell.pad)
  local on_pad = pad.get_item_count(ITEM)
  if on_pad > 0 and not case.pad_seen_tick then case.pad_seen_tick = age end
  if case.drain and on_pad > 0 then
    case.drained = case.drained + pad.remove{name = ITEM, count = on_pad}
  end
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Static section feasibility for the assignment design", ignored_by_interaction = true}.location = {16, 16}
  script.on_event(defines.events.on_rocket_launch_ordered, function(event)
    local case = event.rocket_silo and by_silo[event.rocket_silo.unit_number]
    if not case then return end
    case.launches = case.launches + 1
    case.first_launch_tick = case.first_launch_tick or age
    local pod = event.rocket and event.rocket.attached_cargo_pod
    if pod then case.launch_cargo = case.launch_cargo + pod.get_inventory(defines.inventory.cargo_unit).get_item_count(ITEM) end
  end)
  script.on_event(defines.events.on_cargo_pod_delivered_cargo, function(event)
    local case = by_force[event.cargo_pod.force.index]
    if case then case.deliveries = case.deliveries + 1 end
  end)
  build()
  for _, case in ipairs(cases) do sample(case) end
end

function scenario.update(tick)
  age = tick
  if tick == SWITCH_AT or tick == SECOND_AT then
    for _, case in ipairs(cases) do
      local switch = tick == SWITCH_AT and case.switch or case.second
      if switch then switch(case) end
    end
  end
  if tick % 30 == 0 then
    for _, case in ipairs(cases) do sample(case) end
  end
end

function scenario.checks()
  local checks = {}
  local function check(case, name, expected, actual)
    checks[#checks + 1] = {name = case.name .. ": " .. name, expected = expected, actual = actual}
  end
  for _, case in ipairs(cases) do
    local s = {
      launches = case.launches, first_launch_tick = case.first_launch_tick, launch_cargo = case.launch_cargo,
      hub = fixture.count(case.hub), neighbour = case.neighbour and fixture.count(case.neighbour) or nil,
      pad = case.cell and fixture.count(case.cell.pad) or nil, drained = case.drained,
      drained_at_switch = case.drained_at_switch, pad_at_switch = case.pad_at_switch,
      hub_at_switch = case.hub_at_switch, hub_seen_tick = case.hub_seen_tick,
      pad_seen_tick = case.pad_seen_tick, incoming_max = case.incoming_max, deliveries = case.deliveries,
      taken = case.taken, incoming_tick = case.incoming_tick
    }
    observe(case, "state", s)
    local first_launch, first_pad = s.first_launch_tick or NEVER, s.pad_seen_tick or NEVER
    if case.name == "limits" then
      observe(case, "limits", {sections = case.section_limit, slots_first = case.slots_first,
        slots_second = case.slots_second, items = case.items})
      check(case, "hub accepts sections", true, case.section_limit > 0)
      check(case, "a section takes item slots", true, case.slots_first > 0)
    elseif case.name == "reserve at source" then
      check(case, "rocket replenished the reserve", true, s.launches >= 1 and s.hub >= 200)
      check(case, "pad never received", 0, s.pad)
      check(case, "providing neighbour was not drained natively", 1000, s.neighbour)
    elseif case.name == "reserve elsewhere" then
      check(case, "no rocket before the switch", true, first_launch > SWITCH_AT)
      check(case, "the lock held the stock from the pad before the switch", "100/0",
        (s.hub_at_switch or -1) .. "/" .. tostring(s.pad_at_switch))
      check(case, "arrival at the source planet brings a rocket", true, s.launches >= 1 and s.hub >= 200)
      check(case, "pad never received", 0, s.pad)
      check(case, "providing neighbour was not drained natively", 1000, s.neighbour)
    elseif case.name == "transport at destination" then
      check(case, "no rocket from a planet that is not the source", 0, s.launches)
      check(case, "pad took the cargo at the destination", "0/100", (s.hub_at_switch or -1) .. "/" .. tostring(s.pad_at_switch))
      check(case, "outside both lists the seeded cargo is held", "300/100", s.hub .. "/" .. tostring(s.pad))
    elseif case.name == "transport both lists" then
      check(case, "rocket came while the request was on", true, s.launches >= 1)
      check(case, "pad got nothing while the request was on", true, first_pad > SWITCH_AT)
      check(case, "pad took the surplus once the request was off", true, s.drained > 0)
    elseif case.name == "depot from planet" then
      check(case, "rockets replenish the depot", true, s.launches >= 1 and (s.hub_at_switch or 0) >= 100)
      check(case, "a second rocket followed the taken stock", true, s.taken and s.taken > 0 and s.launches >= 2)
      check(case, "pad never received", 0, s.pad)
    elseif case.name == "depot from platforms" then
      check(case, "working silos made no rocket", 0, s.launches)
      check(case, "pad took the depot stock on the working orbit", "0/100", (s.hub_at_switch or -1) .. "/" .. tostring(s.pad_at_switch))
      check(case, "outside the working orbit the depot holds its cargo", "300/100", s.hub .. "/" .. tostring(s.pad))
    elseif case.name == "provider point disabled" then
      check(case, "disabled provider point held the cargo from the pad", 0, s.pad_at_switch)
      check(case, "enabled provider point lets the pad take it", 100, s.pad)
    elseif case.name == "minimum delivery count 1001" then
      check(case, "no rocket for the item", 0, s.launches)
    elseif case.name == "rocket control" then
      check(case, "control rocket came", true, s.launches >= 1 and s.hub >= 200)
    end
  end
  return checks
end

return scenario
