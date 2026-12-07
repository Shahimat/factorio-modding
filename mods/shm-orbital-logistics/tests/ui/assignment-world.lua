local options = require("run-options")
local OWNER = "shm-orbital-logistics"
local PREFIX = "⚙ Orbital Logistics — v2 "
local IRON, COPPER = "iron-plate", "copper-plate"
local MIX = { IRON, COPPER, "steel-plate", "stone-brick", "coal", "battery", "plastic-bar" }
local FINISH_AT, RESULT_AT = 12000, 12700
local cases, by_silo, by_force = {}, {}, {}
local checks = {}
local age, player, failed, frozen = 0, nil, false, false

local function emit(event)
  event.protocol, event.run_id, event.tick = 1, options.run_id, game.tick
  log("SHM_UI_TEST " .. helpers.table_to_json(event))
end

local function check(name, expected, actual)
  checks[#checks + 1] = {name = name, expected = expected, actual = actual}
end

local function safely(callback)
  local ok, message = pcall(callback)
  if not ok then
    failed = true
    emit{type = "error", source = "assignment-world", message = tostring(message)}
  end
end

local function pass()
  remote.call(OWNER, "pass")
end

local function inventory(entity)
  return assert(entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main))
end

local function count(entity, item)
  return inventory(entity).get_item_count{name = item or IRON, quality = "normal"}
end

local function incoming(entity)
  local point = entity.get_logistic_point(entity.type == "cargo-landing-pad"
    and defines.logistic_member_index.cargo_landing_pad_requester
    or defines.logistic_member_index.space_platform_hub_requester)
  local total = 0
  for _, entry in pairs(point and point.targeted_items_deliver or {}) do
    if entry.name == IRON and entry.quality == "normal" then total = total + entry.count end
  end
  return total
end

local function contents_count(contents, item)
  local total = 0
  for _, entry in pairs(contents) do
    if entry.name == item and entry.quality == "normal" then total = total + entry.count end
  end
  return total
end

local function set(list)
  local result = {}
  for _, name in ipairs(list or {}) do result[name] = true end
  return result
end

local function new_case(name)
  local force = game.create_force("assignment-" .. (#cases + 1))
  force.research_all_technologies()
  local case = {
    name = name, force = force, entities = {}, roles = {}, filters = {}, at = {},
    pods = {}, routes = {}, launches = 0, launched = 0, introduced = 0,
    errors = {}, drained = 0,
  }
  cases[#cases + 1] = case
  by_force[force.index] = case
  return case
end

local function hub(case, role, flag)
  local platform = assert(case.force.create_space_platform{
    name = case.name .. " " .. role, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  local value = assert(platform.hub)
  value.destructible = false
  value.request_missing_construction_materials = false
  value.providing_to_other_platforms = flag or false
  value.get_inventory(defines.inventory.hub_main).clear()
  local sections = value.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if sections.get_section(index).is_manual then sections.remove_section(index) end
  end
  case.entities[role] = value
  case.roles[value.unit_number] = role
  return value
end

local function seed(case, entity, item, amount)
  if amount == 0 then return end
  assert(inventory(entity).insert{name = item, quality = "normal", count = amount} == amount,
    case.name .. ": fixture stock did not fit")
  if item == IRON then case.introduced = case.introduced + amount end
end

local function assign(case, entity, spec)
  local key = spec.key or case.roles[entity.unit_number]
  player.force = case.force
  local id = remote.call("shm-orbital-ui-tests", "debug_assignment_add", player.index, entity.surface.platform.index)
  local items = {}
  for index, entry in ipairs(spec.items) do items[index] = {name = entry[1], min = entry[2]} end
  remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, entity.surface.platform.index, {
    id = id, name = spec.name or key, kind = spec.kind, from = set(spec.from), to = set(spec.to),
    source = spec.source, sink = spec.sink, supply = spec.supply, proxy = spec.proxy == true,
    blocks = { {active = true, items = items} },
  })
  case.filters[key] = id
  return id
end

local function patch(case, entity, key, changes)
  player.force = case.force
  local id = assert(case.filters[key or case.roles[entity.unit_number]], "No assignment " .. tostring(key))
  local payload = {id = id}
  for name, value in pairs(changes) do
    if name == "from" or name == "to" then
      payload[name] = set(value)
    elseif name ~= "items" then
      payload[name] = value
    end
  end
  if changes.items then
    local items = {}
    for index, entry in ipairs(changes.items) do items[index] = {name = entry[1], min = entry[2]} end
    payload.blocks = { {active = true, items = items} }
  end
  remote.call("shm-orbital-ui-tests", "debug_assignment", player.index, entity.surface.platform.index, payload)
end

local function cell(case, silos)
  local planet = assert(game.planets.nauvis)
  local surface = planet.surface or planet.create_surface()
  local origin = {x = 512 + #cases * 160, y = 512}
  surface.request_to_generate_chunks(origin, 2)
  surface.force_generate_chunk_requests()
  local tiles = {}
  for x = origin.x - 12, origin.x + 24 do
    for y = origin.y - 10, origin.y + 24 do tiles[#tiles + 1] = {name = "foundation", position = {x, y}} end
  end
  for _, entity in pairs(surface.find_entities_filtered{
    area = {{origin.x - 12, origin.y - 10}, {origin.x + 25, origin.y + 25}}
  }) do
    assert(entity.force.name == "neutral" or entity.force.name == "enemy", "Fixture overlaps a non-fixture entity")
    entity.destroy()
  end
  surface.set_tiles(tiles)
  local function create(name, x, y)
    local entity = assert(surface.create_entity{name = name, position = {origin.x + x, origin.y + y}, force = case.force})
    entity.destructible = false
    return entity
  end
  local pad = create("cargo-landing-pad", 16, 0)
  case.entities.planet, case.pad = pad, pad
  case.roles[pad.unit_number] = "planet"
  if not silos then return end
  local power = create("electric-energy-interface", 12, 20)
  power.electric_interface_mode = defines.electric_interface_mode.primary_output
  power.power_usage = 0
  create("substation", -8, 0)
  create("substation", 8, 0)
  create("substation", 8, 14)
  local roboport = create("roboport", 7, 4)
  roboport.get_inventory(defines.inventory.roboport_robot).insert{name = "logistic-robot", count = 50}
  local provider = create("infinity-chest", 5.5, 0.5)
  provider.override_logistic_mode = defines.logistic_mode.passive_provider
  provider.set_infinity_container_filter(1, {name = IRON, count = 5000, mode = "at-least"})
  for index = 1, silos do
    local silo = create("rocket-silo", 0.5, 0.5 + (index - 1) * 14)
    silo.use_transitional_requests = true
    silo.rocket_parts = silo.prototype.rocket_parts_required
    by_silo[silo.unit_number] = case
  end
end

local function demand(case, amount, drain)
  local section = assert(case.pad.get_logistic_sections().add_section("planet request"))
  section.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = amount})
  case.drain = drain == true
end

local function section_state(entity)
  local parts = {}
  local sections = entity.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    local role = string.sub(section.group, 1, #PREFIX) == PREFIX and string.match(section.group, " ([%w_-]+) · ") or nil
    if role then parts[#parts + 1] = role .. "=" .. tostring(section.active) end
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function section_slots(entity)
  local parts = {}
  local sections = entity.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if string.sub(section.group, 1, #PREFIX) == PREFIX then
      for _, slot in pairs(section.filters) do
        parts[#parts + 1] = table.concat({slot.value.name, tostring(slot.min), slot.import_from and slot.import_from.name or "-"}, ":")
      end
    end
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function assignment_slots(entity, id)
  local parts = {}
  local marker = " f" .. id .. " "
  local sections = entity.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if string.sub(section.group, 1, #PREFIX) == PREFIX and string.find(section.group, marker, 1, true) then
      for _, slot in pairs(section.filters) do
        parts[#parts + 1] = table.concat({slot.value.name, tostring(slot.min), slot.import_from and slot.import_from.name or "-"}, ":")
      end
    end
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function observe_departure(event)
  if frozen then return end
  local pod = event.cargo_pod
  local case = by_force[pod.force.index]
  if not case then return end
  case.pods[pod.unit_number] = pod
  local origin, destination = pod.cargo_pod_origin, pod.cargo_pod_destination.station
  local cargo = pod.get_inventory(defines.inventory.cargo_unit).get_contents()
  case.routes[#case.routes + 1] = {
    source = origin and origin.valid and case.roles[origin.unit_number] or "rocket",
    destination = destination and destination.valid and case.roles[destination.unit_number] or "other",
    tick = age, iron = contents_count(cargo, IRON), copper = contents_count(cargo, COPPER),
  }
end

local function observe_rocket(event)
  if frozen then return end
  local case = by_silo[event.rocket_silo.unit_number]
  if not case then return end
  case.launches = case.launches + 1
  local pod = assert(event.rocket.attached_cargo_pod, "Automatic rocket has no physical cargo pod")
  case.pods[pod.unit_number] = pod
  case.launched = case.launched + contents_count(pod.get_inventory(defines.inventory.cargo_unit).get_contents(), IRON)
end

local function pods_to(case, role)
  local number, amount = 0, 0
  for _, route in ipairs(case.routes) do
    if route.destination == role then
      number = number + 1
      amount = amount + route.iron
    end
  end
  return number, amount
end

local function route_amount(case, from, to)
  local total = 0
  for _, route in ipairs(case.routes) do
    if route.source == from and route.destination == to then total = total + route.iron end
  end
  return total
end

local function discover_pods(case)
  for _, entity in pairs(case.entities) do
    if entity.valid and entity.type == "space-platform-hub" then
      for _, pod in pairs(entity.surface.find_entities_filtered{type = "cargo-pod"}) do
        if pod.valid and not case.pods[pod.unit_number] then case.pods[pod.unit_number] = pod end
      end
    end
  end
end

local function sample(case)
  discover_pods(case)
  local physical = case.drained
  for _, entity in pairs(case.entities) do physical = physical + count(entity) end
  for _, pod in pairs(case.pods) do
    if pod.valid then physical = physical + pod.get_inventory(defines.inventory.cargo_unit).get_item_count(IRON) end
  end
  if physical ~= case.introduced + case.launched and not case.errors.ledger then
    case.errors.ledger = "tick " .. age .. ": physical=" .. physical .. ", introduced+launched=" .. (case.introduced + case.launched)
  end
end

local function drain(case)
  if not case.drain then return end
  local pad = inventory(case.pad)
  local on_pad = pad.get_item_count(IRON)
  if on_pad > 0 then
    case.drained = case.drained + pad.remove{name = IRON, count = on_pad}
  end
end

local function build()
  local reserve = new_case("reserve from planets")
  local r = hub(reserve, "reserve", true)
  assign(reserve, r, {kind = "reserve", source = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(reserve, 1)
  demand(reserve, 100, false)
  reserve.at[6000] = function(c)
    c.stock_at_switch, c.launches_at_switch = count(r), c.launches
    patch(c, r, nil, {from = {"vulcanus"}})
  end
  reserve.verify = function(c)
    check(c.name .. ": rocket replenished the reserve over the source planet", true,
      c.launches_at_switch >= 1 and c.stock_at_switch >= 200)
    check(c.name .. ": the hub giving flag is forced off", false, r.providing_to_other_platforms)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    check(c.name .. ": away from the source planet the reserve keeps its stock", c.stock_at_switch, count(r))
    check(c.name .. ": no rocket away from the source planet", c.launches_at_switch, c.launches)
    check(c.name .. ": away from the source planet the lock is on and the request off", "hold=true,req_vulcanus=false",
      section_state(r))
  end

  local pods_case = new_case("reserve from platforms")
  local taken = hub(pods_case, "reserve")
  assign(pods_case, taken, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  local supplier = hub(pods_case, "supplier")
  assign(pods_case, supplier, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 500}}})
  seed(pods_case, supplier, IRON, 400)
  cell(pods_case, nil)
  demand(pods_case, 100, false)
  pods_case.verify = function(c)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the reserve got its quota by a mod pod", 200, count(taken))
    check(c.name .. ": one pod of exactly the shortage from the supplier", "1/200", number .. "/" .. amount)
    check(c.name .. ": the pad took from the transport at its To, not from the reserve", "100/100", count(supplier) .. "/" .. count(c.pad))
    check(c.name .. ": no rocket without a request", 0, c.launches)
  end

  local transport = new_case("transport gives and holds")
  local carrier = hub(transport, "transport")
  assign(transport, carrier, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 200}}})
  seed(transport, carrier, IRON, 300)
  cell(transport, nil)
  demand(transport, 100, true)
  transport.at[5900] = function(c) c.stock_at_switch = count(carrier) end
  transport.at[6000] = function(c)
    c.drained_at_switch = c.drained
    patch(c, carrier, nil, {to = {"vulcanus"}})
    seed(c, carrier, IRON, 300)
  end
  transport.verify = function(c)
    check(c.name .. ": the pad took the whole cargo at To", 300, c.drained_at_switch)
    check(c.name .. ": the transport was emptied at To", 0, c.stock_at_switch)
    check(c.name .. ": outside both lists the cargo is held", "300/same", count(carrier) .. "/" .. (c.drained == c.drained_at_switch and "same" or c.drained))
    check(c.name .. ": no rocket for a planet that is not the source", 0, c.launches)
    check(c.name .. ": outside both lists the lock is on and the request off", "hold=true,req_fulgora=false",
      section_state(carrier))
  end

  local both = new_case("transport both lists")
  local dual = hub(both, "transport")
  assign(both, dual, {kind = "transport", source = "planet", from = {"nauvis"}, to = {"nauvis"}, items = {{IRON, 400}}})
  cell(both, 1)
  demand(both, 50, true)
  both.at[3000] = function(c) c.drained_before_rocket = c.drained end
  both.verify = function(c)
    check(c.name .. ": the rocket came while the request was on", 1, c.launches)
    check(c.name .. ": the pad got nothing while the transport was short", 0, c.drained_before_rocket)
    check(c.name .. ": the pad took the surplus above the quota", true, c.drained > c.drained_before_rocket)
    check(c.name .. ": the quota stays protected from the pad", true, count(dual) >= 300)
  end

  local down = new_case("depot from platforms")
  local store = hub(down, "depot")
  assign(down, store, {kind = "depot", supply = "planet", from = {"nauvis"}, items = {{IRON, 200}}})
  local donor = hub(down, "donor")
  assign(down, donor, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 400}}})
  seed(down, donor, IRON, 400)
  local collector = hub(down, "collector")
  assign(down, collector, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 100}}})
  cell(down, nil)
  demand(down, 100, true)
  down.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": the transport supplied the depot by pods", 200, route_amount(c, "donor", "depot"))
    check(c.name .. ": without the proxy the depot gives collectors nothing", 0, route_amount(c, "depot", "collector"))
    check(c.name .. ": the collector was served by the transport directly", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot is empty: the pad took everything", "0/0", count(store) .. "/" .. count(donor))
    check(c.name .. ": the pad took from the depot and from the transport at its To", 300, c.drained)
    check(c.name .. ": the depot ordered nothing from the planet", 0, c.launches)
  end

  local proxy = new_case("depot holds for collectors")
  local buffer = hub(proxy, "depot")
  assign(proxy, buffer, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}}})
  local short = hub(proxy, "collector")
  assign(proxy, short, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 5000}}})
  seed(proxy, buffer, IRON, 100)
  cell(proxy, nil)
  demand(proxy, 100, true)
  proxy.at[2500] = function(c)
    c.hold_while_short = section_state(buffer)
    c.drained_while_short = c.drained
  end
  proxy.at[5000] = function(c)
    patch(c, short, nil, {items = {{IRON, 100}}})
    seed(c, buffer, IRON, 200)
  end
  proxy.verify = function(c)
    check(c.name .. ": the collector got what the depot had by a pod", 100, count(short))
    check(c.name .. ": the lock is on while a collector is short", "hold=true", c.hold_while_short)
    check(c.name .. ": the pad got nothing while a collector was short", 0, c.drained_while_short)
    check(c.name .. ": the lock is off once the collector demand is gone", "hold=false", section_state(buffer))
    check(c.name .. ": the pad was served then", 200, c.drained - c.drained_while_short)
    check(c.name .. ": the depot ordered nothing from the planet", 0, c.launches)
  end

  local up = new_case("depot from planet")
  local station = hub(up, "depot")
  assign(up, station, {kind = "depot", supply = "platform", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(up, 1)
  demand(up, 100, false)
  local taker = hub(up, "collector")
  assign(up, taker, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 100}}})
  up.at[4500] = function(c)
    c.collector_before, c.stock_before = count(taker), count(station)
    patch(c, station, nil, {proxy = true})
  end
  up.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": rockets filled the depot", true, c.stock_before >= 200)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    check(c.name .. ": without the proxy collectors get nothing", 0, c.collector_before)
    check(c.name .. ": with the proxy the collector got its quota by a pod", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot gave exactly the shortage", 100, c.stock_before - count(station))
  end

  local fed = new_case("depot feeds a transport collector")
  local supplied = hub(fed, "donor")
  assign(fed, supplied, {kind = "depot", supply = "platform", from = {"nauvis"}, items = {{IRON, 200}}})
  seed(fed, supplied, IRON, 400)
  local hauler = hub(fed, "collector")
  assign(fed, hauler, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"aquilo"}, sink = "any",
    items = {{IRON, 100}}})
  cell(fed, nil)
  demand(fed, 100, false)
  fed.at[4500] = function(c)
    c.pods_before, c.stock_before = #c.routes, count(supplied)
    patch(c, supplied, nil, {proxy = true})
  end
  fed.verify = function(c)
    local number, amount = pods_to(c, "collector")
    check(c.name .. ": without the proxy the transport got nothing and the depot kept its stock", "0/400",
      c.pods_before .. "/" .. c.stock_before)
    check(c.name .. ": with the proxy the transport got its shortage by one pod", "1/100", number .. "/" .. amount)
    check(c.name .. ": the depot gave exactly the shortage", 100, c.stock_before - count(supplied))
    check(c.name .. ": the transport keeps the delivered quota", 100, count(hauler))
    check(c.name .. ": the pad never received", 0, count(c.pad))
  end

  local bulk = new_case("depot feeds a transport collector with many items")
  local assortment = {}
  for index, name in ipairs(MIX) do assortment[index] = {name, 10} end
  local packed = hub(bulk, "donor")
  assign(bulk, packed, {kind = "depot", supply = "platform", proxy = true, from = {"nauvis"}, items = assortment})
  for _, name in ipairs(MIX) do seed(bulk, packed, name, 10) end
  local loader = hub(bulk, "collector")
  assign(bulk, loader, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"aquilo"}, sink = "any",
    items = assortment})
  bulk.verify = function(c)
    local number = pods_to(c, "collector")
    local left, got = {}, {}
    for _, name in ipairs(MIX) do
      left[#left + 1] = count(packed, name)
      got[#got + 1] = count(loader, name)
    end
    check(c.name .. ": one pod per item", #MIX, number)
    check(c.name .. ": no pod to any other destination", 0, #c.routes - number)
    check(c.name .. ": the depot gave everything away", "0/0/0/0/0/0/0", table.concat(left, "/"))
    check(c.name .. ": the transport got ten of each item", "10/10/10/10/10/10/10", table.concat(got, "/"))
  end

  local exchange = new_case("exchange on one orbit")
  local market = hub(exchange, "depot")
  assign(exchange, market, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 200}, {COPPER, 200}}})
  local a = hub(exchange, "transport A")
  assign(exchange, a, {key = "a-out", name = "A out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{IRON, 400}}})
  assign(exchange, a, {key = "a-in", name = "A in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{COPPER, 200}}})
  local b = hub(exchange, "transport B")
  assign(exchange, b, {key = "b-out", name = "B out", kind = "transport", source = "platforms", from = {"vulcanus"}, to = {"nauvis"}, items = {{COPPER, 400}}})
  assign(exchange, b, {key = "b-in", name = "B in", kind = "transport", source = "platforms", from = {"nauvis"}, to = {"vulcanus"}, items = {{IRON, 200}}})
  seed(exchange, a, IRON, 400)
  seed(exchange, b, COPPER, 400)
  exchange.at[7000] = function(c) c.routes_at_rest = #c.routes end
  exchange.verify = function(c)
    check(c.name .. ": the depot took iron from A and copper from B", "200/200", count(market, IRON) .. "/" .. count(market, COPPER))
    check(c.name .. ": A took copper and B iron", "200/200", count(a, COPPER) .. "/" .. count(b, IRON))
    check(c.name .. ": the transports handed over all their cargo", "0/0", count(a, IRON) .. "/" .. count(b, COPPER))
    check(c.name .. ": the flow converged: no new pod after saturation", c.routes_at_rest, #c.routes)
    check(c.name .. ": no rocket in a platform-only exchange", 0, c.launches)
  end

  local cycle = new_case("no circulation of one item")
  local keep = hub(cycle, "depot")
  assign(cycle, keep, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  seed(cycle, keep, IRON, 100)
  local shuttle = hub(cycle, "shuttle")
  assign(cycle, shuttle, {kind = "transport", source = "platforms", from = {"nauvis"}, to = {"nauvis"}, items = {{IRON, 100}}})
  cycle.verify = function(c)
    check(c.name .. ": not a single pod", 0, #c.routes)
    check(c.name .. ": the depot kept its cargo", 100, count(keep))
    check(c.name .. ": the shuttle stayed empty", 0, count(shuttle))
  end

  local vanilla = new_case("vanilla platform not served")
  local giver = hub(vanilla, "giver")
  assign(vanilla, giver, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 500}}})
  seed(vanilla, giver, IRON, 500)
  local plain = hub(vanilla, "plain", true)
  local request = assert(plain.get_logistic_sections().add_section("plain request"))
  request.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = 50, request_from = "platforms", import_from = "nauvis"})
  vanilla.verify = function(c)
    check(c.name .. ": the dispatcher sent no pod", 0, #c.routes)
    check(c.name .. ": the hub with assignments gives nothing natively", 0, count(plain))
    check(c.name .. ": the transport kept its cargo", 500, count(giver))
  end

  local any = new_case("any source prefers pods")
  local mix = hub(any, "reserve")
  assign(any, mix, {kind = "reserve", source = "any", from = {"nauvis"}, items = {{IRON, 1000}}})
  local source = hub(any, "supplier")
  assign(any, source, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 1000}}})
  seed(any, source, IRON, 1000)
  cell(any, 1)
  any.verify = function(c)
    check(c.name .. ": the reserve got its quota by a pod", 1000, count(mix))
    check(c.name .. ": the supplier was emptied", 0, count(source))
    check(c.name .. ": the rocket was not ordered", 0, c.launches)
  end

  local anywhere = new_case("reserve over any planet")
  local roaming = hub(anywhere, "reserve")
  assign(anywhere, roaming, {kind = "reserve", source = "planet", from = {}, items = {{IRON, 200}}})
  cell(anywhere, 1)
  demand(anywhere, 100, false)
  anywhere.verify = function(c)
    local seen = {}
    for name, prototype in pairs(prototypes.space_location) do
      seen[#seen + 1] = name .. "=" .. tostring(prototype.map_gen_settings ~= nil)
    end
    table.sort(seen)
    log("ASSIGNMENT_SECTIONS " .. c.name .. " " .. section_slots(roaming) .. " state=" .. section_state(roaming) .. " stock=" .. count(roaming) .. " planets=" .. table.concat(seen, " "))
    check(c.name .. ": the rocket replenished the reserve over the planet it stands on", true, c.launches == 1 and count(roaming) >= 200)
    check(c.name .. ": the pad never received", 0, count(c.pad))
    local _, entries = string.gsub(section_slots(roaming), ",", "")
    local planets = 0
    for _, prototype in pairs(prototypes.space_location) do
      if prototype.map_gen_settings ~= nil then planets = planets + 1 end
    end
    check(c.name .. ": one request slot per planet of the map in import", planets + 1, entries + 1)
  end

  local open = new_case("transport with an empty To")
  local elsewhere = hub(open, "loaded elsewhere")
  assign(open, elsewhere, {kind = "transport", source = "planet", from = {"fulgora"}, to = {}, items = {{IRON, 200}}})
  seed(open, elsewhere, IRON, 300)
  local source = hub(open, "loaded here")
  assign(open, source, {kind = "transport", source = "planet", from = {"nauvis"}, to = {}, items = {{IRON, 200}}})
  seed(open, source, IRON, 300)
  cell(open, nil)
  demand(open, 100, true)
  open.verify = function(c)
    check(c.name .. ": away from the source planet the pad took the cargo", 300, c.drained)
    check(c.name .. ": over the source planet the cargo is held", 300, count(source))
    check(c.name .. ": no rocket while the quota is met", 0, c.launches)
    check(c.name .. ": over the source planet the request is on and there is no lock", "req_nauvis=true", section_state(source))
    check(c.name .. ": away from the source planet no section is on", "req_fulgora=false", section_state(elsewhere))
  end

  local idle = new_case("arrival does not oblige")
  local arrival = hub(idle, "transport")
  assign(idle, arrival, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 200}}})
  seed(idle, arrival, IRON, 300)
  cell(idle, nil)
  idle.verify = function(c)
    check(c.name .. ": the cargo stayed aboard without a pad demand", 300, count(arrival))
  end

  local kept = new_case("reserve is never a supplier")
  local full_reserve = hub(kept, "full reserve")
  assign(kept, full_reserve, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  seed(kept, full_reserve, IRON, 200)
  local second = hub(kept, "other reserve")
  assign(kept, second, {key = "other", name = "other reserve", kind = "reserve", source = "platforms", from = {}, items = {{IRON, 100}}})
  kept.verify = function(c)
    check(c.name .. ": not a single pod", 0, #c.routes)
    check(c.name .. ": the filled reserve kept its stock", 200, count(full_reserve))
    check(c.name .. ": the other reserve got nothing from it", 0, count(second))
  end

  local depots = new_case("depots do not feed depots")
  local full = hub(depots, "full depot")
  assign(depots, full, {kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  seed(depots, full, IRON, 100)
  local empty = hub(depots, "empty depot")
  assign(depots, empty, {key = "empty", name = "empty depot", kind = "depot", supply = "planet", from = {"nauvis"}, proxy = true, items = {{IRON, 100}}})
  depots.verify = function(c)
    check(c.name .. ": not a single pod between the depots", 0, #c.routes)
    check(c.name .. ": both depots kept their stock", "100/0", count(full) .. "/" .. count(empty))
  end

  local shared = new_case("one item one assignment")
  local first = hub(shared, "first")
  assign(shared, first, {key = "first", name = "first", kind = "reserve", source = "platforms", from = {}, items = {{IRON, 100}}})
  assign(shared, first, {key = "second", name = "second", kind = "reserve", source = "platforms", from = {}, items = {{COPPER, 100}}})
  shared.at[1000] = function(c)
    player.force = shared.force
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, first.surface.platform.index, c.filters.second, 1,
      { {name = COPPER, min = 100}, {name = IRON, min = 50} })
    c.slots_after_pick = assignment_slots(first, c.filters.second)
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, first.surface.platform.index, c.filters.first, 1,
      { {name = IRON, min = 100}, {name = COPPER, min = 50} })
    c.earlier_after_pick = assignment_slots(first, c.filters.first)
    c.notices = remote.call("shm-orbital-ui-tests", "debug_notices")
  end
  shared.at[2000] = function(c)
    patch(c, first, "second", {items = {{COPPER, 100}, {IRON, 50}}})
    c.slots_while_foreign = assignment_slots(first, c.filters.second)
  end
  shared.at[4000] = function(c)
    patch(c, first, "first", {items = {}})
    c.slots_after_release = assignment_slots(first, c.filters.second)
    c.first_slots = assignment_slots(first, c.filters.first)
  end
  shared.verify = function(c)
    check(c.name .. ": a pick of an item kept by another assignment is not added", "copper-plate:0:-", c.slots_after_pick)
    check(c.name .. ": an earlier assignment cannot take an item from a later one by a manual pick", "iron-plate:0:-", c.earlier_after_pick)
    check(c.name .. ": the refused pick is recorded for the pane", true, c.notices:find("iron-plate", 1, true) ~= nil)
    check(c.name .. ": an external edit leaves the item with the smaller id", "copper-plate:0:-", c.slots_while_foreign)
    check(c.name .. ": the released item returns to the other assignment", "copper-plate:0:-,iron-plate:0:-", c.slots_after_release)
    check(c.name .. ": the assignment without items has no sections", "", c.first_slots)
  end

  local sealed = new_case("transport delivers to platforms only")
  local carrier = hub(sealed, "giver")
  assign(sealed, carrier, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"},
    sink = "platforms", items = {{IRON, 200}}})
  seed(sealed, carrier, IRON, 300)
  local neighbour = hub(sealed, "reserve")
  assign(sealed, neighbour, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(sealed, nil)
  demand(sealed, 100, true)
  sealed.verify = function(c)
    check(c.name .. ": the pad got nothing from a transport that delivers to platforms only", 0, c.drained)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the reserve got its quota by a pod", "1/200", number .. "/" .. amount)
    check(c.name .. ": the transport kept the surplus", 100, count(carrier))
    check(c.name .. ": the lock is on at the destination", "hold=true,req_fulgora=false", section_state(carrier))
  end

  local surfaced = new_case("transport delivers to the planet only")
  local landed = hub(surfaced, "giver")
  assign(surfaced, landed, {kind = "transport", source = "planet", from = {"fulgora"}, to = {"nauvis"},
    sink = "planet", items = {{IRON, 300}}})
  seed(surfaced, landed, IRON, 300)
  local bystander = hub(surfaced, "reserve")
  assign(surfaced, bystander, {kind = "reserve", source = "platforms", from = {"nauvis"}, items = {{IRON, 200}}})
  cell(surfaced, nil)
  demand(surfaced, 100, true)
  surfaced.verify = function(c)
    check(c.name .. ": the pad took the whole cargo at To", 300, c.drained)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the dispatcher sent no pod to the reserve", "0/0", number .. "/" .. amount)
    check(c.name .. ": the reserve got nothing", 0, count(bystander))
    check(c.name .. ": no lock at the destination", "hold=false,req_fulgora=false", section_state(landed))
  end

  local unassigned = new_case("assignment removed")
  local former = hub(unassigned, "giver")
  assign(unassigned, former, {kind = "transport", source = "platforms", from = {"fulgora"}, to = {"nauvis"}, items = {{IRON, 300}}})
  seed(unassigned, former, IRON, 300)
  local needy = hub(unassigned, "reserve")
  assign(unassigned, needy, {kind = "reserve", source = "platforms", from = {}, items = {{IRON, 200}}})
  unassigned.at[4000] = function(c)
    player.force = c.force
    local on_hub = count(needy)
    if on_hub > 0 then
      c.introduced = c.introduced - inventory(needy).remove{name = IRON, count = on_hub}
    end
    remote.call("shm-orbital-ui-tests", "debug_assignment_remove", player.index, former.surface.platform.index, c.filters.giver)
    c.sections_after_removal = section_state(former)
  end
  unassigned.verify = function(c)
    local number, amount = pods_to(c, "reserve")
    check(c.name .. ": the removed assignment took its sections along", "", c.sections_after_removal)
    check(c.name .. ": no second pod to the short reserve", "1/200", number .. "/" .. amount)
    check(c.name .. ": the former supplier kept the rest of its cargo", 100, count(former))
    check(c.name .. ": the short reserve got nothing", 0, count(needy))
  end

  local guarded = new_case("shared group edits preserve player data")
  local guarded_hub = hub(guarded, "reserve")
  local guarded_id = assign(guarded, guarded_hub, {kind = "reserve", source = "platforms", items = {{IRON, 12}}})
  guarded.at[500] = function(c)
    player.force = c.force
    local platform_index = guarded_hub.surface.platform.index
    local sections = guarded_hub.get_logistic_sections()
    local name, renamed = "Player ore", "Renamed ore"
    local member = assert(sections.add_section(name))
    member.set_slot(1, {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = 12, max = 42})
    sections.remove_section(member.index)
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, name, false)
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, platform_index, guarded_id, 1,
      {{name = IRON, quality = "normal", pos = 1, min = 12}})
    c.unchanged_max = c.force.get_logistic_group(name).filters[1].max

    local before = sections.sections_count
    while sections.sections_count < 100 do assert(sections.add_section("")) end
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, renamed, true)
    local retained = c.force.get_logistic_group(name)
    c.retained_max = retained and retained.filters[1].max
    c.no_empty_group = c.force.get_logistic_group(renamed) == nil
    while sections.sections_count > before do sections.remove_section(sections.sections_count) end
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform_index, guarded_id, 1, renamed, true)
    local replacement = c.force.get_logistic_group(renamed)
    c.renamed_max = replacement and replacement.filters[1].max
    c.old_removed = c.force.get_logistic_group(name) == nil
  end
  guarded.verify = function(c)
    check(c.name .. ": unchanged board keeps the native maximum", 42, c.unchanged_max)
    check(c.name .. ": a full hub keeps the old group with all fields", 42, c.retained_max)
    check(c.name .. ": failed rename leaves no empty group", true, c.no_empty_group)
    check(c.name .. ": retry transfers the maximum before deleting the original", "42/true", tostring(c.renamed_max) .. "/" .. tostring(c.old_removed))
  end

  local toggle = new_case("mod off and on")
  local switched = hub(toggle, "transport")
  assign(toggle, switched, {kind = "transport", source = "planet", from = {"nauvis"}, to = {"fulgora"}, items = {{IRON, 200}}})
  toggle.late = true
  toggle.at[FINISH_AT + 10] = function(c)
    c.sections_before = section_state(switched)
    remote.call("shm-orbital-ui-tests", "set_enabled", false)
  end
  toggle.at[FINISH_AT + 310] = function(c)
    c.sections_off, c.flag_off = section_state(switched), switched.providing_to_other_platforms
    patch(c, switched, nil, {items = {{IRON, 175}}})
    c.edited_off, c.edited_flag = section_state(switched), switched.providing_to_other_platforms
    remote.call("shm-orbital-ui-tests", "set_enabled", true)
  end
  toggle.verify = function(c)
    check(c.name .. ": the assignment had its two sections, the request on over its source planet", "hold=false,req_nauvis=true", c.sections_before)
    check(c.name .. ": off removes the mod's sections", "", c.sections_off)
    check(c.name .. ": off restores the hub giving flag", true, c.flag_off)
    check(c.name .. ": editing while off leaves the hub released", "/true", c.edited_off .. "/" .. tostring(c.edited_flag))
    check(c.name .. ": on writes the same sections again", c.sections_before, section_state(switched))
    check(c.name .. ": on forces the hub giving flag off again", false, switched.providing_to_other_platforms)
  end
end

local function verify_common(case)
  local errors = {}
  for name, message in pairs(case.errors) do errors[#errors + 1] = name .. ": " .. message end
  table.sort(errors)
  check(case.name .. ": no invariant violation", "", table.concat(errors, "; "))
  local reserved, loaded = 0, false
  for _, entity in pairs(case.entities) do reserved = reserved + incoming(entity) end
  for _, pod in pairs(case.pods) do
    if pod.valid and not pod.get_inventory(defines.inventory.cargo_unit).is_empty() then loaded = true end
  end
  check(case.name .. ": no reservations left", 0, reserved)
  check(case.name .. ": no loaded pod left in flight", false, loaded)
  log("ASSIGNMENT_ACCEPTANCE " .. case.name .. " " .. helpers.table_to_json{
    routes = case.routes, launches = case.launches, drained = case.drained,
  })
end

local function verify(case)
  sample(case)
  verify_common(case)
  case.verify(case)
  case.done = true
end

local function capture(role)
  game.take_screenshot{player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false}
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
  safely(function() observe_departure(event) end)
end)
script.on_event(defines.events.on_rocket_launch_ordered, function(event)
  safely(function() observe_rocket(event) end)
end)

script.on_event(defines.events.on_player_created, function(event)
  safely(function()
    assert(not game.simulation, "Assignment acceptance must run on an ordinary map")
    assert(script.active_mods[OWNER], "Production mod is missing")
    assert(script.active_mods["shm-ui-test-engine"], "The mod's test adapter is missing")
    assert(settings.global["shm-orbital-logistics-enabled"].value, "Production controller is disabled")
    player = assert(game.get_player(event.player_index))
    player.gui.screen.add{type = "label", caption = "Assignment acceptance", ignored_by_interaction = true}.location = {16, 16}
    build()
    if not options.negative then pass() end
    game.speed = 10
    emit{type = "started", scenario = "orbital-assignments-production-world"}
  end)
end)

script.on_event(defines.events.on_tick, function()
  if not player or failed then return end
  safely(function()
    age = age + 1
    if age == 1 and options.negative then
      for _, case in ipairs(cases) do
        for role, entity in pairs(case.entities) do
          if role == "supplier" or role == "donor" or role == "giver" or role == "transport A" or role == "transport B" then
            local stock = count(entity)
            if stock > 0 then
              case.introduced = case.introduced - inventory(entity).remove{name = IRON, count = stock}
            end
          end
        end
      end
    end
    if not frozen then
      for _, case in ipairs(cases) do
        if not case.done then
          local action = case.at[age]
          if action then action(case) end
          drain(case)
        end
      end
      if age % 30 == 0 then
        for _, case in ipairs(cases) do
          if not case.done then sample(case) end
        end
      end
    end
    if age == 120 then capture("before")
    elseif age == FINISH_AT then
      for _, case in ipairs(cases) do
        if not case.late then verify(case) end
      end
    elseif age == RESULT_AT then
      for _, case in ipairs(cases) do
        if not case.done then verify(case) end
      end
      frozen = true
    elseif age == RESULT_AT + 3 then emit{type = "result", checks = checks}
    elseif age == RESULT_AT + 30 then capture("after")
    elseif age == RESULT_AT + 31 then emit{type = "complete"}
    end
  end)
end)
