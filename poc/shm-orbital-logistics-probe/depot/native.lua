-- Native-only candidate probes. No items are moved by this controller.
-- Each original group has iron AND copper; the policy belongs to the group.
local fixture = require("probe-fixture")
local scenario = {
  name = "orbital-depot-native", actions = {},
  capture = {before = 120, after = 8600}, result_at = 8000
}
local items = {"iron-plate", "copper-plate"}
local cases, by_silo = {}, {}

local function block(entity, amount, from, label)
  local section = assert(entity.get_logistic_sections().add_section(label))
  for index, item in ipairs(items) do
    section.set_slot(index, {
      value = {type = "item", name = item, quality = "normal", comparator = "="},
      min = amount, request_from = from, import_from = "nauvis"
    })
  end
  return section
end

local function missing(entity, item)
  return math.max(0, 50 - fixture.count(entity, item) - fixture.incoming(entity, item))
end

local function trace(event)
  local pod = event.cargo_pod
  local origin = pod.cargo_pod_origin
  local destination = pod.cargo_pod_destination.station
  if not origin or not destination then return end
  local cargo = pod.get_inventory(defines.inventory.cargo_unit).get_contents()
  for _, case in ipairs(cases) do
    if origin == case.hub or origin == case.donor then
      local route = {
        source = origin == case.hub and "depot" or "donor",
        destination = destination == case.hub and "depot" or destination == case.target and "platform" or destination == case.cell.pad and "planet" or "other",
        tick = game.tick, cargo = cargo
      }
      case.routes[#case.routes + 1] = route
    end
    if origin == case.target then case.reexports = case.reexports + 1 end
  end
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Native whole-block switching capability probe", ignored_by_interaction = true}.location = {16, 16}
  script.on_event(defines.events.on_rocket_launch_ordered, function(event)
    local case = event.rocket_silo and by_silo[event.rocket_silo.unit_number]
    if case then case.launches = case.launches + 1 end
  end)
  script.on_event(defines.events.on_cargo_pod_started_ascending, trace)
  for index, spec in ipairs({
    {name = "static selective planet guard", kind = "guard"},
    {name = "static all-zero guard", kind = "guard", guard_source = "all"},
    {name = "down proxy off native", kind = "down"},
    {name = "down proxy on whole-block cycle", kind = "cycle"},
    {name = "down proxy on late copper", kind = "cycle", late = true}
  }) do
    local force = game.create_force("depot-native-" .. index)
    force.research_all_technologies()
    local hub = fixture.platform(force, spec.name)
    local donor = fixture.platform(force, spec.name .. " donor")
    local target = fixture.platform(force, spec.name .. " requester")
    local cell = fixture.planet_cell(force, index)
    cell.provider.set_infinity_container_filter(2, {name = "copper-plate", count = 5000, mode = "at-least"})
    hub.providing_to_other_platforms = true
    donor.providing_to_other_platforms = true
    -- Keep donors from bypassing the depot and dumping straight to the pad.
    block(donor, 0, "planet", spec.name .. " donor retain from planet")
    local original = block(hub, 50, "platforms", spec.name .. " original")
    local guard = block(hub, 0, "planet", spec.name .. " service")
    if spec.guard_source == "all" then
      for slot, item in ipairs(items) do
        guard.set_slot(slot, {
          value = {type = "item", name = item, quality = "normal", comparator = "="},
          min = 0, request_from = "all"
        })
      end
    end
    guard.active = spec.kind == "guard"
    local demand = block(target, 50, "platforms", spec.name .. " target demand")
    local retain = assert(target.get_logistic_sections().add_section())
    for slot, item in ipairs(items) do
      retain.set_slot(slot, {value = {type = "item", name = item, quality = "normal", comparator = "="}, min = 0, request_from = "all"})
    end
    -- A protected native requester (positive platforms + all0) would itself
    -- invite rockets. Keep it off during the inbound negative control.
    demand.active = false
    local pad_demand = block(cell.pad, 50, nil, spec.name .. " planet demand")
    pad_demand.active = spec.kind ~= "guard"
    -- No donor supply before tick 2500: a working silo tests forbidden input.
    local case = {
      spec = spec, hub = hub, donor = donor, target = target, cell = cell,
      original = original, guard = guard, demand = demand, pad_demand = pad_demand,
      launches = 0, routes = {}, transitions = {}, reexports = 0, filling = true
    }
    cases[#cases + 1] = case
    by_silo[cell.silo.unit_number] = case
  end
end

local function switch_cycle(case, age)
  local has_stock = false
  for _, item in ipairs(items) do
    if fixture.count(case.hub, item) + fixture.incoming(case.hub, item) > 0 then has_stock = true end
  end
  local filling = not has_stock
  if filling ~= case.filling then
    case.transitions[#case.transitions + 1] = {tick = game.tick, filling = filling}
    case.filling = filling
  end
  case.original.active = filling
  case.guard.active = not filling
  if not filling then
    for slot, item in ipairs(items) do
      case.guard.set_slot(slot, {
        value = {type = "item", name = item, quality = "normal", comparator = "="},
        min = 0, request_from = missing(case.target, item) > 0 and "planet" or "platforms",
        import_from = "nauvis"
      })
    end
  end
end

function scenario.update(age)
  if age == 2400 then
    for _, case in ipairs(cases) do
      case.before_donor = {
        launches = case.launches, iron = fixture.count(case.hub, "iron-plate"), copper = fixture.count(case.hub, "copper-plate"),
        incoming = fixture.incoming(case.hub, "iron-plate") + fixture.incoming(case.hub, "copper-plate")
      }
    end
  elseif age == 2500 then
    for _, case in ipairs(cases) do
      if case.spec.kind ~= "guard" then
        -- From here this is an OUTBOUND/whole-block scheduling probe. Disable
        -- this fixture silo before opening the protected requester, otherwise
        -- its own all0 source widening would pollute the warehouse result.
        case.cell.silo.use_transitional_requests = false
        -- Target is disabled until the depot has received a reservation:
        -- otherwise the donor could satisfy it directly and invalidate priority.
        case.demand.active = false
        for _, item in ipairs(items) do
          if not (case.spec.late and item == "copper-plate") then
            assert(case.donor.insert{name = item, count = 150} == 150)
          end
        end
      end
    end
  elseif age == 5000 then
    for _, case in ipairs(cases) do
      if case.spec.late then assert(case.donor.insert{name = "copper-plate", count = 150} == 150) end
    end
  end
  if age % 10 ~= 0 then return end
  for _, case in ipairs(cases) do
    if case.spec.kind == "cycle" then switch_cycle(case, age) end
    -- Alternate only the fixture donor/requester availability, to prevent a
    -- donor -> final requester bypass from pretending to be depot forwarding.
    if age >= 2500 and case.spec.kind ~= "guard" then
      local receiving = case.spec.kind == "cycle" and case.filling
        or case.spec.kind == "down" and fixture.count(case.hub, "iron-plate") + fixture.incoming(case.hub, "iron-plate") == 0
      case.donor.providing_to_other_platforms = receiving
      case.demand.active = not receiving
      -- In the final late-copper observation window keep the donor AVAILABLE.
      -- Otherwise a missing refill could be blamed on this fixture's provider
      -- window rather than the original whole block remaining inactive.
      if case.spec.late and age >= 7000 then case.donor.providing_to_other_platforms = true end
    end
  end
end

function scenario.checks()
  local checks = {}
  for _, case in ipairs(cases) do
    local prefix = case.spec.name
    log("DEPOT_OBSERVATION " .. prefix .. " before donor " .. helpers.table_to_json(case.before_donor))
    log("DEPOT_OBSERVATION " .. prefix .. " native routes " .. helpers.table_to_json(case.routes))
    log("DEPOT_OBSERVATION " .. prefix .. " whole-block transitions " .. helpers.table_to_json(case.transitions))
    if case.spec.kind == "guard" then
      checks[#checks + 1] = {name = prefix .. ": zero guard also permits unwanted rocket", expected = true, actual = case.before_donor.launches > 0}
      checks[#checks + 1] = {name = prefix .. ": warehouse actually has planetary stock or incoming", expected = true,
        actual = case.before_donor.iron + case.before_donor.copper + case.before_donor.incoming > 0}
    else
      checks[#checks + 1] = {name = prefix .. ": no unwanted rocket", expected = 0, actual = case.launches}
      for _, item in ipairs(items) do
        local observed = {hub = fixture.count(case.hub, item), donor = fixture.count(case.donor, item), platform = fixture.count(case.target, item), pad = fixture.count(case.cell.pad, item), incoming = fixture.incoming(case.hub, item)}
        log("DEPOT_OBSERVATION " .. prefix .. " " .. item .. " " .. helpers.table_to_json(observed))
        -- These are user-facing requirements, not inverted candidate failures.
        checks[#checks + 1] = {name = prefix .. " " .. item .. ": platform received", expected = case.spec.kind == "down" and 0 or 50, actual = observed.platform}
        checks[#checks + 1] = {name = prefix .. " " .. item .. ": planet received", expected = 50, actual = observed.pad}
      end
      if case.spec.late then
        checks[#checks + 1] = {name = prefix .. ": donor remains available in final observation", expected = true, actual = case.donor.providing_to_other_platforms}
        log("DEPOT_OBSERVATION " .. prefix .. " final original block active " .. tostring(case.original.active))
      end
    end
    checks[#checks + 1] = {name = prefix .. ": protected requester did not re-export", expected = 0, actual = case.reexports}
  end
  return checks
end

return scenario
