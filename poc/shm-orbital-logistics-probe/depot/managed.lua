-- Managed-path feasibility only, not production transport.
-- Source/receiver intent remains in whole inactive iron+copper groups.
-- Actual goods move only in real cargo pods, by native stack transfer.
local fixture = require("probe-fixture")
local scenario = {
  name = "orbital-depot-managed", actions = {},
  capture = {before = 120, after = 9000}, result_at = 8400
}
local items = {"iron-plate", "copper-plate"}
local cases, by_silo = {}, {}

local function block(entity, amount, from, label, active)
  local section = assert(entity.get_logistic_sections().add_section(label))
  for slot, item in ipairs(items) do
    section.set_slot(slot, {value = {type = "item", name = item, quality = "normal", comparator = "="},
      min = amount, request_from = from, import_from = "nauvis"})
  end
  section.active = active ~= false
  return section
end

local function lock(entity, label)
  local section = assert(entity.get_logistic_sections().add_section(label))
  for slot, item in ipairs(items) do
    section.set_slot(slot, {value = {type = "item", name = item, quality = "normal", comparator = "="},
      min = 0, request_from = "all"})
  end
end

local function wanted(entity, item)
  return math.max(0, 50 - fixture.count(entity, item) - fixture.incoming(entity, item))
end

local function send(case, source, destination, payload, role)
  if #payload == 0 then return end
  local pod = assert(source.create_cargo_pod(), "No available fixture hatch")
  local inventory = assert(pod.get_inventory(defines.inventory.cargo_unit))
  local origin = fixture.inventory(source)
  for slot, stack in ipairs(payload) do
    local remaining = stack.count
    for index = 1, #origin do
      local original = origin[index]
      if original.valid_for_read and original.name == stack.name and original.quality.name == "normal" then
        local before = original.count
        inventory[slot].transfer_stack(original, remaining)
        remaining = remaining - (before - (original.valid_for_read and original.count or 0))
        if remaining == 0 then break end
      end
    end
    assert(remaining == 0, "Fixture stack did not fit real cargo inventory")
  end
  case.pods[#case.pods + 1] = pod
  pod.cargo_pod_destination = {type = defines.cargo_destination.station, station = destination, transform_launch_products = false}
  for _, stack in ipairs(payload) do
    case.inflight_ok = case.inflight_ok and fixture.incoming(destination, stack.name) >= stack.count
  end
  case.dispatches[#case.dispatches + 1] = {role = role, tick = game.tick, cargo = payload}
end

local function dispatch(case, destination, planet)
  local payload = {}
  for _, item in ipairs(items) do
    local allowed = planet and case.spec.direction == "down" or not planet and case.spec.proxy
    local missing = allowed and wanted(destination, item) or 0
    if planet and case.spec.proxy and wanted(case.target, item) > 0 then missing = 0 end
    local amount = math.min(missing, fixture.count(case.hub, item))
    if amount > 0 then payload[#payload + 1] = {name = item, count = amount, quality = "normal"} end
  end
  send(case, case.hub, destination, payload, planet and "planet output" or "platform output")
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Whole-block managed input and output feasibility", ignored_by_interaction = true}.location = {16, 16}
  script.on_event(defines.events.on_rocket_launch_ordered, function(event)
    local case = event.rocket_silo and by_silo[event.rocket_silo.unit_number]
    if case then
      case.launches = case.launches + 1
      local pod = assert(event.rocket.attached_cargo_pod, "Ordered rocket has no physical cargo pod")
      case.pods[#case.pods + 1] = pod
      for _, stack in pairs(pod.get_inventory(defines.inventory.cargo_unit).get_contents()) do
        if stack.quality == "normal" then
          case.launched[stack.name] = (case.launched[stack.name] or 0) + stack.count
        end
      end
    end
  end)
  script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
    local pod = event.cargo_pod
    local origin = pod.cargo_pod_origin
    local destination = pod.cargo_pod_destination.station
    for _, case in ipairs(cases) do
      if origin == case.target then case.reexports = case.reexports + 1 end
      if origin == case.hub then
        case.routes[#case.routes + 1] = destination == case.target and "platform" or destination == case.cell.pad and "planet" or "other"
      end
    end
  end)
  for index, spec in ipairs({
    {name = "managed up proxy off", direction = "up", proxy = false},
    {name = "managed up proxy on", direction = "up", proxy = true},
    {name = "managed down proxy off", direction = "down", proxy = false, stock = 50},
    {name = "managed down proxy on scarce", direction = "down", proxy = true, stock = 50},
    {name = "managed down proxy on enough", direction = "down", proxy = true, stock = 100}
  }) do
    local force = game.create_force("depot-managed-" .. index)
    force.research_all_technologies()
    local hub = fixture.platform(force, spec.name)
    local target = fixture.platform(force, spec.name .. " requester")
    local donor = fixture.platform(force, spec.name .. " donor")
    local cell = fixture.planet_cell(force, index)
    -- 5000 iron fills this infinity chest before its second filter can
    -- produce copper. Both supplies must fit, or the second rocket starves.
    cell.provider.set_infinity_container_filter(1, {name = "iron-plate", count = 2000, mode = "at-least"})
    cell.provider.set_infinity_container_filter(2, {name = "copper-plate", count = 2000, mode = "at-least"})
    -- A second ordinary automatic silo permits both item types to travel in
    -- real rockets, without scripting a launch or replenishing finished goods.
    local second_silo = assert(cell.silo.surface.create_entity{
      name = "rocket-silo", force = force,
      position = {x = cell.silo.position.x, y = cell.silo.position.y + 14}
    })
    second_silo.use_transitional_requests = true
    second_silo.rocket_parts = second_silo.prototype.rocket_parts_required
    second_silo.destructible = false
    hub.providing_to_other_platforms = true
    donor.providing_to_other_platforms = true
    local original = block(hub, 50, spec.direction == "up" and "planet" or "platforms", spec.name .. " original", spec.direction == "up")
    lock(hub, spec.name .. " private output guard")
    -- Inactive quantitative intent is deliberate: a managed receiver must
    -- accept pods AND expose native incoming without a positive native request.
    block(target, 50, "platforms", spec.name .. " requester intent", false)
    lock(target, spec.name .. " retain receipt")
    block(donor, 0, "planet", spec.name .. " donor planet guard")
    block(cell.pad, 50, nil, spec.name .. " planet demand")
    local case = {spec = spec, hub = hub, target = target, donor = donor, cell = cell,
      original = original, pods = {}, dispatches = {}, routes = {},
      launches = 0, launched = {}, reexports = 0, inflight_ok = true}
    cases[#cases + 1] = case
    by_silo[cell.silo.unit_number] = case
    by_silo[second_silo.unit_number] = case
    if spec.direction == "down" then
      for _, item in ipairs(items) do assert(donor.insert{name = item, count = spec.stock} == spec.stock) end
    end
  end
end

function scenario.update(age)
  if age == 2400 then
    for _, case in ipairs(cases) do
      case.first_launches = case.launches
      case.first_inventory = fixture.count(case.hub, "iron-plate") + fixture.count(case.hub, "copper-plate")
    end
  elseif age == 2500 then
    for _, case in ipairs(cases) do
      if case.spec.direction == "down" then
        local payload = {}
        for _, item in ipairs(items) do payload[#payload + 1] = {name = item, quality = "normal", count = case.spec.stock} end
        send(case, case.donor, case.hub, payload, "platform input without positive request")
      end
    end
  end
  if age % 30 ~= 0 then return end
  for _, case in ipairs(cases) do
    dispatch(case, case.target, false)
    dispatch(case, case.cell.pad, true)
  end
end

function scenario.checks()
  local checks = {}
  for _, case in ipairs(cases) do
    local spec = case.spec
    log("DEPOT_OBSERVATION " .. spec.name .. " dispatches " .. helpers.table_to_json(case.dispatches))
    log("DEPOT_OBSERVATION " .. spec.name .. " source native routes " .. helpers.table_to_json(case.routes))
    log("DEPOT_OBSERVATION " .. spec.name .. " actual rocket cargo " .. helpers.table_to_json(case.launched))
    checks[#checks + 1] = {name = spec.name .. ": native incoming covers each real pod", expected = true, actual = case.inflight_ok}
    checks[#checks + 1] = {name = spec.name .. ": protected recipient did not re-export", expected = 0, actual = case.reexports}
    if spec.direction == "down" then
      checks[#checks + 1] = {name = spec.name .. ": working silos made no forbidden rocket request", expected = 0, actual = case.launches}
      checks[#checks + 1] = {name = spec.name .. ": no stock before donor delivery", expected = 0, actual = case.first_inventory}
      checks[#checks + 1] = {name = spec.name .. ": original quantitative block remains inactive", expected = false, actual = case.original.active}
    else
      checks[#checks + 1] = {name = spec.name .. ": ordinary automatic rocket supply exists", expected = true, actual = case.launches > 0}
    end
    for _, item in ipairs(items) do
      local pod_stock = 0
      for _, pod in ipairs(case.pods) do
        if pod.valid then pod_stock = pod_stock + pod.get_inventory(defines.inventory.cargo_unit).get_item_count(item) end
      end
      local observed = {hub = fixture.count(case.hub, item), donor = fixture.count(case.donor, item),
        platform = fixture.count(case.target, item), pad = fixture.count(case.cell.pad, item), pod_stock = pod_stock}
      local platform = spec.proxy and 50 or 0
      local planet = spec.direction == "down" and math.min(50, spec.stock - platform) or 0
      log("DEPOT_OBSERVATION " .. spec.name .. " " .. item .. " " .. helpers.table_to_json(observed))
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": platform amount", expected = platform, actual = observed.platform}
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": planet amount", expected = planet, actual = observed.pad}
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": physical item conservation", expected = spec.stock or case.launched[item] or 0,
        actual = observed.hub + observed.donor + observed.platform + observed.pad + observed.pod_stock}
      if spec.direction == "up" then
        checks[#checks + 1] = {name = spec.name .. " " .. item .. ": native supply filled the block target", expected = true, actual = observed.hub >= 50}
      end
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": all incoming reservations closed", expected = 0,
        actual = fixture.incoming(case.hub, item) + fixture.incoming(case.target, item) + fixture.incoming(case.cell.pad, item)}
    end
  end
  return checks
end

return scenario
