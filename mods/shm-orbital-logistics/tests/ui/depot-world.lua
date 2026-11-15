-- Приёмка РЕАЛЬНОГО мода на одноразовой обычной карте, без FactorioTest.
-- Здесь только fixture/lifecycle и наблюдение: ни выбора перевозчика, ни
-- create_cargo_pod, ни вставки доставленного товара в получателя.
-- Единственная команда production-контроллеру — публичный remote.pass.
local options = require("run-options")
local cases, by_force, by_silo, surfaces = {}, {}, {}, {}
local checks = {}
local age, player, failed, frozen = 0, nil, false, false
local setting = "shm-orbital-logistics-enabled"
local finish_at = 12000
local normal = {
  {name = "iron-plate", quality = "normal"},
  {name = "copper-plate", quality = "normal"}
}

local function name_of(value)
  return type(value) == "string" and value or value and value.name
end

local function key(sku)
  return sku.name .. "@" .. (name_of(sku.quality) or "normal")
end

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
    emit{type = "error", source = "production-depot-world", message = tostring(message)}
  end
end

local function pass()
  remote.call("shm-orbital-logistics", "pass")
end

local function inventory(entity)
  return assert(entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main))
end

local function count(entity, sku)
  return inventory(entity).get_item_count{name = sku.name, quality = sku.quality}
end

local function incoming(entity, sku)
  local point = entity.get_logistic_point(entity.type == "cargo-landing-pad"
    and defines.logistic_member_index.cargo_landing_pad_requester
    or defines.logistic_member_index.space_platform_hub_requester)
  local total = 0
  for _, entry in pairs(point and point.targeted_items_deliver or {}) do
    if key(entry) == key(sku) then total = total + entry.count end
  end
  return total
end

local function contents_count(contents, sku)
  local total = 0
  for _, entry in pairs(contents) do
    if key(entry) == key(sku) then total = total + entry.count end
  end
  return total
end

local function original_state(section, slots)
  local state = {group = section.group, multiplier = section.multiplier, count = section.filters_count, slots = {}}
  for _, index in ipairs(slots) do
    local slot = section.get_slot(index)
    local value = slot.value or {}
    state.slots[#state.slots + 1] = {
      index = index, name = value.name, type = value.type, quality = name_of(value.quality),
      comparator = value.comparator, min = slot.min, max = slot.max,
      minimum_delivery_count = slot.minimum_delivery_count,
      request_from = slot.request_from, import_from = name_of(slot.import_from)
    }
  end
  return helpers.table_to_json(state)
end

local function block(case, entity, label, skus, amount, source, opts)
  opts = opts or {}
  local section = assert(entity.get_logistic_sections().add_section(opts.group or case.name .. " " .. label))
  local slots = {}
  for index, sku in ipairs(skus) do
    -- Разрыв позиций ловит уплотнение/неполное восстановление исходного блока.
    local position = index == 1 and 1 or index * 3
    slots[#slots + 1] = position
    section.set_slot(position, {
      value = {type = "item", name = sku.name, quality = sku.quality, comparator = opts.comparator or "="},
      min = amount, max = opts.max, minimum_delivery_count = opts.minimum_delivery_count,
      request_from = source, import_from = opts.import_from
    })
  end
  section.multiplier = opts.multiplier or 1
  section.active = opts.active ~= false
  if opts.original then
    case.originals[#case.originals + 1] = {
      section = section, slots = slots, saved = original_state(section, slots),
      active = section.active, managed = opts.managed == true
    }
  end
  return section
end

local function platform(case, role)
  local object = assert(case.force.create_space_platform{
    name = case.name .. " " .. role, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  object.apply_starter_pack()
  local hub = assert(object.hub)
  hub.destructible = false
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = true
  case.entities[role] = hub
  surfaces[hub.surface.index] = hub.surface
  return hub
end

local function new_case(name, skus)
  local force = game.create_force("production-depot-" .. (#cases + 1))
  force.research_all_technologies()
  local case = {
    name = name, force = force, skus = skus or normal, entities = {}, originals = {},
    introduced = {}, launched = {}, pods = {}, routes = {}, deliveries = 0,
    launches = 0, incoming_seen = {}, high_water = {}, invariant_errors = {},
    opened = false, burst_ok = true, reexports = 0, silos = {}
  }
  cases[#cases + 1] = case
  by_force[force.index] = case
  case.hub = platform(case, "warehouse")
  return case
end

local function seed(case, entity, sku, amount)
  if amount == 0 then return end
  assert(inventory(entity).insert{name = sku.name, quality = sku.quality, count = amount} == amount,
    case.name .. ": fixture stock did not fit")
  case.introduced[key(sku)] = (case.introduced[key(sku)] or 0) + amount
end

local function seed_block(case, entity, skus, amount)
  for _, sku in ipairs(skus) do seed(case, entity, sku, amount) end
end

local function planet_cell(case, with_silos)
  local planet = assert(game.planets.nauvis)
  local surface = planet.surface or planet.create_surface()
  surfaces[surface.index] = surface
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
  if not with_silos then return end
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
  -- Обе партии должны помещаться одновременно, иначе iron заполняет сундук
  -- раньше copper и отрицательный тест получает неработающий positive control.
  for index, sku in ipairs(normal) do
    provider.set_infinity_container_filter(index, {name = sku.name, count = 2000, mode = "at-least"})
  end
  for _, y in ipairs({0.5, 14.5}) do
    local silo = create("rocket-silo", 0.5, y)
    silo.use_transitional_requests = true
    silo.rocket_parts = silo.prototype.rocket_parts_required
    case.silos[#case.silos + 1] = silo
    by_silo[silo.unit_number] = case
  end
  case.roboport, case.provider = roboport, provider
end

local function donor(case, amount, skus, label, ordinary)
  skus = skus or normal
  local hub = platform(case, label or "donor")
  if options.negative then hub.providing_to_other_platforms = false end
  if not ordinary then
    block(case, hub, (label or "donor") .. " cargo [cargo→nauvis]", skus, 0, "planet", {import_from = "vulcanus"})
  end
  block(case, hub, (label or "donor") .. " planet guard", skus, 0, "planet", {import_from = "nauvis"})
  seed_block(case, hub, skus, amount)
  return hub
end

local function target(case, skus, amount)
  skus = skus or normal
  local hub = platform(case, "ordinary-recipient")
  hub.providing_to_other_platforms = false
  case.target = hub
  case.demand = block(case, hub, "ordinary platform request", skus, amount or 50, "platforms",
    {import_from = "nauvis", active = false})
  -- Именно ordinary recipient, НЕ managed/legacy warehouse. Без силосов
  -- положительный platforms + all0 безопасно удерживает результат от площадки.
  block(case, hub, "retain received cargo", skus, 0, "all")
  return hub
end

local function managed(case, direction, proxy, skus, amount, opts)
  opts = opts or {}
  opts.original, opts.managed = true, true
  opts.import_from = "nauvis"
  return block(case, case.hub, "original [depot:*;" .. direction .. (proxy and ";proxy" or "") .. "]",
    skus or normal, amount, direction == "up" and "planet" or "platforms", opts)
end

local function register_pod(case, pod)
  assert(pod.unit_number, "Physical cargo pod has no stable identity")
  case.pods[pod.unit_number] = pod
end

local function role_of(case, entity)
  for role, candidate in pairs(case.entities) do
    if candidate == entity then return role end
  end
  return entity and entity.name or "unknown"
end

local function observe_departure(event)
  if frozen then return end
  local pod = event.cargo_pod
  local case = by_force[pod.force.index]
  if not case then return end
  register_pod(case, pod)
  local destination = pod.cargo_pod_destination.station
  local origin = pod.cargo_pod_origin
  local cargo = assert(pod.get_inventory(defines.inventory.cargo_unit)).get_contents()
  local route = {source = role_of(case, origin), destination = role_of(case, destination), tick = age, cargo = cargo}
  case.routes[#case.routes + 1] = route
  if origin == case.target then case.reexports = case.reexports + 1 end
  if origin == case.hub and destination == case.pad and case.priority then
    for _, sku in ipairs(case.output_skus or normal) do
      if contents_count(cargo, sku) > 0
        and count(case.target, sku) + incoming(case.target, sku) < 50 then
        case.invariant_errors.priority = "planet output started before platform stock + incoming covered its demand"
      end
    end
  end
  if origin == case.donor and destination == case.hub and case.opened then
    for _, sku in ipairs(case.output_skus or normal) do
      if contents_count(cargo, sku) > 0 and count(case.hub, sku) > 0 then case.partial_refill = true end
    end
  end
end

local function observe_rocket(event)
  if frozen then return end
  local case = by_silo[event.rocket_silo.unit_number]
  if not case then return end
  case.launches = case.launches + 1
  local pod = assert(event.rocket.attached_cargo_pod, "Automatic rocket has no physical cargo pod")
  register_pod(case, pod)
  for _, entry in pairs(assert(pod.get_inventory(defines.inventory.cargo_unit)).get_contents()) do
    case.launched[key(entry)] = (case.launched[key(entry)] or 0) + entry.count
  end
end

local function discover_pods()
  for _, surface in pairs(surfaces) do
    for _, pod in pairs(surface.find_entities_filtered{type = "cargo-pod"}) do
      local case = by_force[pod.force.index]
      local origin = pod.cargo_pod_origin
      -- Груз в ещё не запущенной ракете пока вне измеряемой космической цепи.
      -- При настоящем launch_ordered он входит в ledger ровно один раз.
      if case and (not origin or origin.type ~= "rocket-silo" or case.pods[pod.unit_number]) then
        register_pod(case, pod)
      end
    end
  end
end

local function route_amount(case, from, to, sku)
  local total = 0
  for _, route in ipairs(case.routes) do
    if route.source == from and route.destination == to then total = total + contents_count(route.cargo, sku) end
  end
  return total
end

local function private_mirror(case, sku)
  local sections = case.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.active then
      for _, slot in pairs(section.filters) do
        if slot.value and key(slot.value) == key(sku) and (slot.min or 0) > 0
          and (slot.request_from == nil or slot.request_from == "planet" or slot.request_from == "all")
          and name_of(slot.import_from) == "nauvis" then return true end
      end
    end
  end
  return false
end

local function active_all_zero(case, sku)
  local sections = case.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.active then
      for _, slot in pairs(section.filters) do
        if slot.value and key(slot.value) == key(sku)
          and (slot.min or 0) == 0 and slot.request_from == "all"
          and not name_of(slot.import_from) then return true end
      end
    end
  end
  return false
end

local function sample(case)
  for _, sku in ipairs(case.skus) do
    local id, physical = key(sku), 0
    for role, entity in pairs(case.entities) do
      local stock, reserved = count(entity, sku), incoming(entity, sku)
      physical = physical + stock
      if entity.type == "space-platform-hub" then
        local trash = entity.get_inventory(defines.inventory.hub_trash)
        if trash then physical = physical + trash.get_item_count{name = sku.name, quality = sku.quality} end
      end
      case.incoming_seen[role] = case.incoming_seen[role] or {}
      case.incoming_seen[role][id] = math.max(case.incoming_seen[role][id] or 0, reserved)
      case.high_water[role] = case.high_water[role] or {}
      case.high_water[role][id] = math.max(case.high_water[role][id] or 0, stock + reserved)
      if case.opened and entity == case.target and stock + reserved > 50 then
        case.invariant_errors.overdelivery = "ordinary recipient stock + native incoming exceeded 50"
      end
      if case.reserve_floor and entity == case.hub and stock < case.reserve_floor then
        case.invariant_errors.reserve = "physical reserve crossed its protected floor"
      end
    end
    for _, pod in pairs(case.pods) do
      if pod.valid then
        local cargo = pod.get_inventory(defines.inventory.cargo_unit)
        if cargo then physical = physical + cargo.get_item_count{name = sku.name, quality = sku.quality} end
      end
    end
    local expected = (case.introduced[id] or 0) + (case.launched[id] or 0)
    if physical ~= expected and not case.invariant_errors[id] then
      case.invariant_errors[id] = "tick " .. age .. ": physical=" .. physical .. ", introduced=" .. expected
    end
    -- Incoming НЕ прибавляется к физической сумме: это резерв тех же pods.
  end
end

local function ready(case, skus, amount)
  for _, sku in ipairs(skus or normal) do
    if count(case.hub, sku) < amount or incoming(case.hub, sku) ~= 0 then return false end
  end
  return true
end

local function open_outputs(case)
  case.opened, case.opened_at = true, age
  if case.demand then case.demand.active = true end
  if case.pad_demand then case.pad_demand.active = true end
  pass()
  -- Десятки проходов в том же тике: cargo остаётся физическим, а резервы
  -- native incoming должны не позволить повторно назначить те же 50.
  for _ = 1, 24 do pass() end
  for _, sku in ipairs(case.output_skus or normal) do
    if case.target and count(case.target, sku) + incoming(case.target, sku) > 50 then case.burst_ok = false end
    if case.pad and count(case.pad, sku) + incoming(case.pad, sku) > (case.pad_want or 50) then case.burst_ok = false end
  end
end

local function expect_amount(case, role, sku, amount)
  check(case.name .. " " .. key(sku) .. " " .. role .. " amount", amount, count(case.entities[role], sku))
end

local function verify_common(case)
  local errors = {}
  for invariant, message in pairs(case.invariant_errors) do errors[#errors + 1] = invariant .. ": " .. message end
  table.sort(errors)
  check(case.name .. ": no invariant violation", "", table.concat(errors, "; "))
  check(case.name .. ": repeated passes respect existing reservations", true, case.burst_ok)
  if case.target then check(case.name .. ": ordinary recipient did not re-export", 0, case.reexports) end
  for index, original in ipairs(case.originals) do
    check(case.name .. ": original block " .. index .. " is byte-field-equivalent", original.saved,
      original_state(original.section, original.slots))
    local expected_active = original.active
    if original.managed then expected_active = false end
    check(case.name .. ": original block " .. index .. " local active", expected_active, original.section.active)
  end
  for _, sku in ipairs(case.skus) do
    local reserved, physical_in_flight = 0, 0
    for _, entity in pairs(case.entities) do reserved = reserved + incoming(entity, sku) end
    for _, pod in pairs(case.pods) do
      if pod.valid then
        local cargo = pod.get_inventory(defines.inventory.cargo_unit)
        if cargo then physical_in_flight = physical_in_flight + cargo.get_item_count{name = sku.name, quality = sku.quality} end
      end
    end
    if not case.observation_only then
      check(case.name .. " " .. key(sku) .. ": no reservations left", 0, reserved)
      check(case.name .. " " .. key(sku) .. ": no loaded pods left in flight", 0, physical_in_flight)
    end
  end
  log("DEPOT_ACCEPTANCE " .. case.name .. " " .. helpers.table_to_json{
    introduced = case.introduced, rocket_cargo = case.launched, routes = case.routes,
    incoming_high_water = case.incoming_seen, stock_and_incoming_high_water = case.high_water
  })
end

local function setup_native_minimum_observation()
  local iron = normal[1]
  local case = new_case("native minimum_delivery_count observation", {iron})
  case.observation_only = true
  case.donor = case.hub
  case.entities.warehouse = nil
  case.entities.donor = case.donor
  block(case, case.donor, "ordinary donor planet guard", {iron}, 0, "planet",
    {import_from = "nauvis", original = true})
  seed(case, case.donor, iron, 1000)
  local recipient = platform(case, "ordinary-recipient")
  case.target = recipient
  recipient.providing_to_other_platforms = false
  local request = block(case, recipient, "native request min50 batch100", {iron}, 50, "platforms",
    {import_from = "nauvis", minimum_delivery_count = 100, original = true})
  block(case, recipient, "native receipt retention", {iron}, 0, "all", {original = true})
  case.update = function()
    if age == 3000 then
      discover_pods()
      local pod_stock = 0
      for _, pod in pairs(case.pods) do
        if pod.valid then
          local cargo = pod.get_inventory(defines.inventory.cargo_unit)
          if cargo then pod_stock = pod_stock + cargo.get_item_count{name = iron.name, quality = iron.quality} end
        end
      end
      local raw = request.get_slot(1)
      case.observation = {
        run_id = options.run_id, scope = "native-control-observation-only", tick = age,
        configured_request_min = 50, configured_minimum_delivery_count = 100, introduced = 1000,
        actual_request = {
          min = raw.min, minimum_delivery_count = raw.minimum_delivery_count or "default",
          request_from = raw.request_from or "planet", import_from = name_of(raw.import_from),
          active = request.active
        },
        donor_providing = case.donor.providing_to_other_platforms,
        donor = count(case.donor, iron), recipient = count(recipient, iron),
        incoming = incoming(recipient, iron), physical_in_pods = pod_stock,
        native_routes = case.routes
      }
      -- НЕТ expected для объёма доставки. 0, 50, 100 или иной результат —
      -- измерение для решения main, не угаданная спецификация manual path.
      log("DEPOT_NATIVE_OBSERVATION " .. helpers.table_to_json(case.observation))
    end
  end
  case.verify = function()
    check(case.name .. ": 3000-tick observation was collected", true, case.observation ~= nil)
    check(case.name .. ": no silo can contaminate this native control", 0, #case.silos)
  end
end

local function setup_matrix()
  for _, spec in ipairs({
    {name = "down proxy off", direction = "down", proxy = false, stock = 100},
    {name = "down proxy on", direction = "down", proxy = true, stock = 100},
    {name = "down proxy on scarce", direction = "down", proxy = true, stock = 50},
    {name = "up proxy off native rocket", direction = "up", proxy = false, stock = 100},
    {name = "up proxy on native rocket", direction = "up", proxy = true, stock = 100}
  }) do
    local case = new_case(spec.name)
    case.spec, case.priority = spec, spec.direction == "down" and spec.proxy
    managed(case, spec.direction, spec.proxy, normal, spec.stock)
    target(case)
    planet_cell(case, spec.direction == "up")
    case.pad_demand = block(case, case.pad, "planet request", normal, 50, nil, {active = false})
    if spec.direction == "down" then case.donor = donor(case, spec.stock) end
    case.update = function()
      if not case.opened and ready(case, normal, spec.stock) then
        if spec.direction == "up" then
          case.mirror_seen = private_mirror(case, normal[1]) and private_mirror(case, normal[2])
          -- Native input принят; затем ordinary recipient открывается без
          -- работающего силоса, иначе его all0 расширит вход до planet.
          for _, silo in ipairs(case.silos) do silo.use_transitional_requests = false end
        end
        open_outputs(case)
      end
    end
    case.verify = function()
      check(case.name .. ": production input reached both items", true, case.opened)
      check(case.name .. ": real cargo deliveries occurred", true, case.deliveries > 0)
      if spec.direction == "up" then
        check(case.name .. ": original inactive, private native input mirror active", true, case.mirror_seen == true)
        check(case.name .. ": actual automatic rocket launch", true, case.launches > 0)
      else
        check(case.name .. ": competition fixture contains no silo", 0, #case.silos)
      end
      for _, sku in ipairs(normal) do
        local wanted_platform = spec.proxy and 50 or 0
        local wanted_planet = spec.direction == "down" and math.min(50, spec.stock - wanted_platform) or 0
        expect_amount(case, "ordinary-recipient", sku, wanted_platform)
        expect_amount(case, "planet", sku, wanted_planet)
        check(case.name .. " " .. key(sku) .. ": production warehouse forwarded to ordinary platform",
          wanted_platform, route_amount(case, "warehouse", "ordinary-recipient", sku))
        check(case.name .. " " .. key(sku) .. ": production warehouse forwarded to pad",
          wanted_planet, route_amount(case, "warehouse", "planet", sku))
        if spec.direction == "up" then
          check(case.name .. " " .. key(sku) .. ": native rocket carried this item", true,
            (case.launched[key(sku)] or 0) > 0)
        else
          check(case.name .. " " .. key(sku) .. ": actual cargo donor supplied warehouse",
            spec.stock, route_amount(case, "donor", "warehouse", sku))
          check(case.name .. " " .. key(sku) .. ": no overfill on managed input", true,
            (case.high_water.warehouse[key(sku)] or 0) <= spec.stock)
        end
      end
    end
  end
end

local function setup_input()
  local case = new_case("continuous no planet backfill")
  managed(case, "down", false, normal, 50)
  target(case) -- Положительный запрос выключен ВСЁ время; не managed depot.
  planet_cell(case, true)
  -- Ordinary guarded donor isolates refill policy from cargo-first priority.
  -- The matrix separately covers real [cargo→nauvis] donors drained at setup.
  case.donor = donor(case, 0, normal, "donor", true)
  block(case, case.pad, "planet request", normal, 100)
  case.update = function()
    if age == 2400 then
      case.pre_donor = case.launches == 0
      for _, sku in ipairs(normal) do
        case.pre_donor = case.pre_donor and count(case.hub, sku) == 0 and incoming(case.hub, sku) == 0
      end
    elseif age == 2500 then
      seed_block(case, case.donor, normal, 150)
      pass()
    end
  end
  case.verify = function()
    check(case.name .. ": empty before late real donor", true, case.pre_donor == true)
    check(case.name .. ": working silos never ordered a rocket", 0, case.launches)
    check(case.name .. ": ordinary recipient demand stayed inactive", false, case.demand.active)
    check(case.name .. ": silos stayed automatic and active", true,
      case.silos[1].active and case.silos[2].active
        and case.silos[1].use_transitional_requests and case.silos[2].use_transitional_requests)
    check(case.name .. ": physical logistic robots and supply remain", true,
      case.roboport.logistic_cell.logistic_network.all_logistic_robots > 0
        and case.provider.get_inventory(defines.inventory.chest).get_item_count("iron-plate") > 0
        and case.provider.get_inventory(defines.inventory.chest).get_item_count("copper-plate") > 0)
    check(case.name .. ": silos and roboport are physically powered", true,
      case.silos[1].energy > 0 and case.silos[2].energy > 0 and case.roboport.energy > 0)
    check(case.name .. ": complete native rockets remained ready", true,
      case.silos[1].rocket_silo_status == defines.rocket_silo_status.rocket_ready
        and case.silos[2].rocket_silo_status == defines.rocket_silo_status.rocket_ready)
    for _, sku in ipairs(normal) do
      expect_amount(case, "warehouse", sku, 50)
      expect_amount(case, "donor", sku, 0)
      expect_amount(case, "ordinary-recipient", sku, 0)
      expect_amount(case, "planet", sku, 100)
      check(case.name .. " " .. key(sku) .. ": repeated donor to warehouse", 150, route_amount(case, "donor", "warehouse", sku))
      check(case.name .. " " .. key(sku) .. ": repeated warehouse to pad", 100, route_amount(case, "warehouse", "planet", sku))
      check(case.name .. " " .. key(sku) .. ": repeated input never overshoots the effective target", true,
        case.high_water.warehouse[key(sku)] <= 50)
      check(case.name .. " " .. key(sku) .. ": native incoming was observed on warehouse", true,
        (case.incoming_seen.warehouse[key(sku)] or 0) > 0)
      check(case.name .. " " .. key(sku) .. ": native incoming was observed on pad", true,
        (case.incoming_seen.planet[key(sku)] or 0) > 0)
    end
  end
  local positive = new_case("same silo chain positive control")
  managed(positive, "up", false, normal, 100)
  planet_cell(positive, true)
  positive.verify = function()
    check(positive.name .. ": automatic rockets actually work", true, positive.launches > 0)
    for _, sku in ipairs(normal) do
      check(positive.name .. " " .. key(sku) .. ": native replenishment", true, count(positive.hub, sku) >= 100)
      check(positive.name .. " " .. key(sku) .. ": actual rocket cargo", true, (positive.launched[key(sku)] or 0) > 0)
    end
  end
end

local function setup_refill()
  local case = new_case("refill after partial delivery without emptying")
  managed(case, "down", false, normal, 100)
  case.donor = donor(case, 200, normal, "donor", true)
  planet_cell(case, false)
  case.pad_demand = block(case, case.pad, "planet request", normal, 50, nil, {active = false})
  case.update = function()
    if not case.opened and ready(case, normal, 100) then open_outputs(case) end
  end
  case.verify = function()
    check(case.name .. ": first full block was reached", true, case.opened)
    check(case.name .. ": production scheduled refill while physical stock remained", true, case.partial_refill == true)
    for _, sku in ipairs(normal) do
      expect_amount(case, "warehouse", sku, 100)
      expect_amount(case, "donor", sku, 50)
      expect_amount(case, "planet", sku, 50)
      check(case.name .. " " .. key(sku) .. ": exact cumulative deficit, not another full target",
        150, route_amount(case, "donor", "warehouse", sku))
      check(case.name .. " " .. key(sku) .. ": stock plus incoming stays at target", true,
        case.high_water.warehouse[key(sku)] <= 100)
    end
  end
  local late = new_case("whole block late copper independent refill")
  managed(late, "down", false, normal, 50)
  late.donor = donor(late, 0, normal, "donor", true)
  seed(late, late.donor, normal[1], 100)
  planet_cell(late, false)
  block(late, late.pad, "planet request", normal, 50)
  late.update = function()
    if age == 4000 then
      late.iron_before_copper = count(late.pad, normal[1]) == 50
      seed(late, late.donor, normal[2], 100)
      pass()
    end
  end
  late.verify = function()
    check(late.name .. ": iron was served before copper existed", true, late.iron_before_copper == true)
    for _, sku in ipairs(normal) do
      expect_amount(late, "warehouse", sku, 50)
      expect_amount(late, "donor", sku, 0)
      expect_amount(late, "planet", sku, 50)
    end
  end
end

local function setup_quality()
  local legendary = {
    {name = "iron-plate", quality = "legendary"},
    {name = "copper-plate", quality = "legendary"}
  }
  local skus = {legendary[1], legendary[2], normal[1], normal[2]}
  local case = new_case("quality multiplier and complete original slots", skus)
  -- Native inter-platform control below delivered 50 despite a minimum of
  -- 100. Preserve this rocket field without inventing a pod batch threshold.
  managed(case, "down", false, legendary, 25, {multiplier = 2, max = 200, minimum_delivery_count = 100})
  case.donor = donor(case, 100, legendary, "donor", true)
  seed_block(case, case.donor, normal, 100) -- Не подходящий по качеству физический груз.
  planet_cell(case, false)
  case.output_skus, case.pad_want = legendary, 25
  case.pad_demand = block(case, case.pad, "legendary planet request", legendary, 25, nil, {active = false})
  case.update = function()
    if not case.opened and ready(case, legendary, 50) then open_outputs(case) end
  end
  case.verify = function()
    check(case.name .. ": multiplied two-item target was reached", true, case.opened)
    for _, sku in ipairs(legendary) do
      expect_amount(case, "warehouse", sku, 50)
      expect_amount(case, "donor", sku, 25)
      expect_amount(case, "planet", sku, 25)
      check(case.name .. " " .. key(sku) .. ": effective goal includes local multiplier", true,
        case.high_water.warehouse[key(sku)] <= 50)
    end
    for _, sku in ipairs(normal) do
      expect_amount(case, "donor", sku, 100)
      expect_amount(case, "warehouse", sku, 0)
      expect_amount(case, "planet", sku, 0)
    end
  end
end

local function setup_capacity_and_metadata()
  local full = new_case("full ordinary recipient reserves no cargo")
  managed(full, "down", true, normal, 100)
  seed_block(full, full.hub, normal, 100)
  target(full)
  local inv = inventory(full.target)
  local amount = inv.get_insertable_count("wood")
  assert(amount > 0 and inv.insert{name = "wood", count = amount} == amount)
  full.update = function()
    if not full.opened then open_outputs(full) end
  end
  full.verify = function()
    check(full.name .. ": receipt inventory is actually full", 0, inv.count_empty_stacks())
    for _, sku in ipairs(normal) do
      expect_amount(full, "warehouse", sku, 100)
      expect_amount(full, "ordinary-recipient", sku, 0)
      check(full.name .. " " .. key(sku) .. ": no outgoing pod", 0,
        route_amount(full, "warehouse", "ordinary-recipient", sku))
    end
  end

  local rare = {{name = "iron-plate", quality = "rare"}, {name = "copper-plate", quality = "rare"}}
  local epic = {{name = "iron-plate", quality = "epic"}, {name = "copper-plate", quality = "epic"}}
  local skus = {rare[1], rare[2], epic[1], epic[2], normal[1], normal[2]}
  local range = new_case("quality range preserves native max predicate", skus)
  managed(range, "up", true, rare, 0, {max = 200, comparator = "≥"})
  seed_block(range, range.hub, rare, 50)
  seed_block(range, range.hub, epic, 50)
  seed_block(range, range.hub, normal, 100)
  local requested = {rare[1], rare[2], epic[1], epic[2]}
  target(range, requested, 50)
  range.output_skus = requested
  range.update = function()
    if not range.opened then open_outputs(range) end
  end
  range.verify = function()
    for _, sku in ipairs(requested) do
      expect_amount(range, "ordinary-recipient", sku, 50)
      expect_amount(range, "warehouse", sku, 0)
    end
    for _, sku in ipairs(normal) do expect_amount(range, "warehouse", sku, 100) end
  end

  local ammo = {name = "firearm-magazine", quality = "normal"}
  local meta = new_case("real stack transfer preserves partially used ammunition", {ammo})
  managed(meta, "up", true, {ammo}, 0)
  seed(meta, meta.hub, ammo, 1)
  local origin = inventory(meta.hub)
  for index = 1, #origin do
    local stack = origin[index]
    if stack.valid_for_read and stack.name == ammo.name then stack.ammo = 3 end
  end
  target(meta, {ammo}, 1)
  meta.output_skus = {ammo}
  meta.update = function()
    if not meta.opened then open_outputs(meta) end
  end
  meta.verify = function()
    expect_amount(meta, "ordinary-recipient", ammo, 1)
    local remaining = -1
    local recipient = inventory(meta.target)
    for index = 1, #recipient do
      local stack = recipient[index]
      if stack.valid_for_read and stack.name == ammo.name then remaining = stack.ammo end
    end
    check(meta.name .. ": original ammunition is not refreshed/recreated", 3, remaining)
  end
  for _, direction in ipairs({"up", "down"}) do
    local excess = new_case(direction .. " native max excess is not cancelled")
    managed(excess, direction, false, normal, 50, {max = 50})
    seed_block(excess, excess.hub, normal, 100)
    planet_cell(excess, false) -- No pad demand: only the native max path may drop.
    excess.verify = function()
      for _, sku in ipairs(normal) do
        expect_amount(excess, "warehouse", sku, 50)
        expect_amount(excess, "planet", sku, 50)
      end
    end
  end
end

local function setup_protection()
  local case = new_case("input protects reserve held cargo and provider flag")
  managed(case, "down", false, normal, 50)
  planet_cell(case, false)
  block(case, case.pad, "planet request", normal, 50)
  for _, role in ipairs({"reserve-donor", "held-cargo-donor", "disabled-provider"}) do
    local hub = platform(case, role)
    seed_block(case, hub, normal, 50)
    if role == "reserve-donor" then
      block(case, hub, "protected [reserve]", normal, 50, "planet", {import_from = "nauvis"})
    elseif role == "held-cargo-donor" then
      block(case, hub, "held [cargo→aquilo]", normal, 50, "planet", {import_from = "vulcanus"})
    else
      hub.providing_to_other_platforms = false
      block(case, hub, "planet guard", normal, 0, "planet", {import_from = "nauvis"})
    end
  end
  case.verify = function()
    for _, sku in ipairs(normal) do
      expect_amount(case, "warehouse", sku, 0)
      expect_amount(case, "planet", sku, 0)
      for _, role in ipairs({"reserve-donor", "held-cargo-donor", "disabled-provider"}) do
        expect_amount(case, role, sku, 50)
        check(case.name .. " " .. key(sku) .. " " .. role .. ": no stolen pod",
          0, route_amount(case, role, "warehouse", sku))
      end
    end
    check(case.name .. ": fixture provider flag is not overwritten", false,
      case.entities["disabled-provider"].providing_to_other_platforms)
  end
  -- Raw active overlap cannot be isolated safely by adding all0: leave the
  -- raw request alone and fail closed on the managed key. Reserve protection
  -- here is intentionally stricter than the legacy soft-protection path.
  local reserve = new_case("same hub reserve overlap preserves all physical stock")
  managed(reserve, "down", true, normal, 50)
  block(reserve, reserve.hub, "own [reserve]", normal, 50, "planet", {import_from = "nauvis"})
  seed_block(reserve, reserve.hub, normal, 100)
  reserve.reserve_floor, reserve.priority = 50, true
  target(reserve)
  planet_cell(reserve, false)
  reserve.pad_demand = block(reserve, reserve.pad, "planet request", normal, 50, nil, {active = false})
  reserve.update = function()
    if not reserve.opened then open_outputs(reserve) end
  end
  reserve.verify = function()
    for _, sku in ipairs(normal) do
      expect_amount(reserve, "warehouse", sku, 100)
      expect_amount(reserve, "ordinary-recipient", sku, 0)
      expect_amount(reserve, "planet", sku, 0)
    end
  end
  local partial = new_case("input takes only unprotected donor surplus")
  managed(partial, "down", false, normal, 50)
  partial.donor = platform(partial, "reserve-donor")
  block(partial, partial.donor, "reserve [reserve]", normal, 50, "planet", {import_from = "nauvis"})
  seed_block(partial, partial.donor, normal, 100)
  planet_cell(partial, false)
  block(partial, partial.pad, "planet request", normal, 50)
  partial.verify = function()
    for _, sku in ipairs(normal) do
      expect_amount(partial, "reserve-donor", sku, 50)
      expect_amount(partial, "warehouse", sku, 0)
      expect_amount(partial, "planet", sku, 50)
      check(partial.name .. " " .. key(sku) .. ": only surplus entered a real pod", 50,
        route_amount(partial, "reserve-donor", "warehouse", sku))
    end
  end
  local flag = new_case("proxy respects disabled platform providing flag")
  managed(flag, "down", true, normal, 100)
  flag.hub.providing_to_other_platforms = false
  seed_block(flag, flag.hub, normal, 100)
  target(flag)
  planet_cell(flag, false)
  flag.pad_demand = block(flag, flag.pad, "planet request", normal, 50, nil, {active = false})
  flag.update = function()
    if not flag.opened then open_outputs(flag) end
  end
  flag.verify = function()
    check(flag.name .. ": providing flag was not changed", false, flag.hub.providing_to_other_platforms)
    for _, sku in ipairs(normal) do
      expect_amount(flag, "warehouse", sku, 50)
      expect_amount(flag, "ordinary-recipient", sku, 0)
      expect_amount(flag, "planet", sku, 50)
    end
  end
end

local function setup_conflicts()
  local steel = {name = "steel-plate", quality = "normal"}
  local skus = {normal[1], normal[2], steel}
  local case = new_case("incompatible managed policies hold only overlapping item", skus)
  managed(case, "down", false, normal, 50)
  managed(case, "up", true, {normal[1], steel}, 50)
  seed(case, case.hub, normal[1], 100)
  seed(case, case.hub, normal[2], 50)
  seed(case, case.hub, steel, 50)
  target(case, skus)
  planet_cell(case, false)
  case.output_skus = skus
  case.pad_demand = block(case, case.pad, "planet requests", skus, 50, nil, {active = false})
  case.update = function()
    if not case.opened then
      case.iron_guard_seen = active_all_zero(case, normal[1])
      case.conflicting_mirror_seen = private_mirror(case, normal[1])
      open_outputs(case)
    end
  end
  case.verify = function()
    check(case.name .. ": contradictory managed key has all0 hold", true, case.iron_guard_seen == true)
    check(case.name .. ": contradictory up key has no quantitative planet mirror", false, case.conflicting_mirror_seen == true)
    expect_amount(case, "warehouse", normal[1], 100)
    expect_amount(case, "ordinary-recipient", normal[1], 0)
    expect_amount(case, "planet", normal[1], 0)
    expect_amount(case, "ordinary-recipient", normal[2], 0)
    expect_amount(case, "planet", normal[2], 50)
    expect_amount(case, "ordinary-recipient", steel, 50)
    expect_amount(case, "planet", steel, 0)
  end
  local foreign = new_case("foreign active same quality is never widened to rocket input")
  managed(foreign, "down", false, normal, 50)
  local raw = block(foreign, foreign.hub, "raw platforms request", {normal[1]}, 37, "platforms",
    {import_from = "nauvis", original = true})
  foreign.donor = donor(foreign, 0, normal, "donor", true)
  planet_cell(foreign, true)
  block(foreign, foreign.pad, "planet requests", normal, 50)
  foreign.update = function()
    if active_all_zero(foreign, normal[1]) then foreign.foreign_guard_seen = true end
    if not raw.active then foreign.raw_deactivated = true end
    if age == 2400 then
      foreign.empty_before_donor = foreign.launches == 0 and count(foreign.hub, normal[1]) == 0
        and incoming(foreign.hub, normal[1]) == 0
    elseif age == 2500 then
      seed(foreign, foreign.donor, normal[1], 37)
      seed(foreign, foreign.donor, normal[2], 100)
      pass()
    end
  end
  foreign.verify = function()
    check(foreign.name .. ": no new all0 on the foreign quantitative key", false, foreign.foreign_guard_seen == true)
    check(foreign.name .. ": raw active was never taken over", false, foreign.raw_deactivated == true)
    check(foreign.name .. ": native platforms request had no planetary input before donor", true,
      foreign.empty_before_donor == true)
    check(foreign.name .. ": automatic silos made no widened rocket request", 0, foreign.launches)
    expect_amount(foreign, "donor", normal[1], 0)
    check(foreign.name .. ": untouched raw native request received its exact 37", 37,
      route_amount(foreign, "donor", "warehouse", normal[1]))
    expect_amount(foreign, "warehouse", normal[2], 50)
    expect_amount(foreign, "planet", normal[2], 50)
  end
end

local function setup_warehouse_exclusion()
  for _, output in ipairs({false, true}) do
    local case = new_case(output and "dispatcher excludes warehouse to warehouse output" or "down dispatcher excludes warehouse input")
    managed(case, "down", true, normal, output and 100 or 50)
    if output then seed_block(case, case.hub, normal, 100) end
    local peer = platform(case, "managed-peer")
    block(case, peer, "managed peer [depot:*;" .. (output and "down" or "up") .. "]", normal, 50,
      output and "platforms" or "planet", {import_from = "nauvis"})
    local legacy = platform(case, "legacy-peer")
    block(case, legacy, "native legacy [depot:*]", normal, 50,
      output and "platforms" or "planet", {import_from = "nauvis"})
    if not output then
      seed_block(case, peer, normal, 50)
      seed_block(case, legacy, normal, 50)
    end
    case.verify = function()
      for _, sku in ipairs(normal) do
        expect_amount(case, "warehouse", sku, output and 100 or 0)
        expect_amount(case, "managed-peer", sku, output and 0 or 50)
        expect_amount(case, "legacy-peer", sku, output and 0 or 50)
        check(case.name .. " " .. key(sku) .. ": no managed peer route", 0,
          route_amount(case, output and "warehouse" or "managed-peer", output and "managed-peer" or "warehouse", sku))
        check(case.name .. " " .. key(sku) .. ": no legacy warehouse route", 0,
          route_amount(case, output and "warehouse" or "legacy-peer", output and "legacy-peer" or "warehouse", sku))
      end
    end
  end
  -- Up intentionally keeps native all/current-orbit input. Its source-side
  -- vanilla rules, unlike our down dispatcher, do not exclude legacy depots.
  local case = new_case("up native input can use unchanged legacy warehouse")
  managed(case, "up", false, normal, 50)
  local legacy = platform(case, "legacy-peer")
  block(case, legacy, "legacy [depot:nauvis]", normal, 50, "planet",
    {import_from = "nauvis", original = true})
  seed_block(case, legacy, normal, 50)
  case.verify = function()
    for _, sku in ipairs(normal) do
      expect_amount(case, "warehouse", sku, 50)
      expect_amount(case, "legacy-peer", sku, 0)
      check(case.name .. " " .. key(sku) .. ": actual native legacy input", 50,
        route_amount(case, "legacy-peer", "warehouse", sku))
    end
  end
end

local function setup_force_isolation()
  for index, amount in ipairs({50, 200}) do
    local sku = normal[index]
    local case = new_case("identical group name remains isolated in force " .. index)
    managed(case, "down", false, {sku}, amount, {group = "Same depot [depot:*;down]"})
    case.donor = donor(case, amount, {sku})
    planet_cell(case, false)
    block(case, case.pad, "planet request", {sku}, 50)
    case.update = function()
      -- Catch even temporary cross-force replacement, not merely eventual
      -- recovery when an incorrectly shared cache happens to expire.
      for _, section in pairs(case.hub.get_logistic_sections().sections) do
        if string.find(section.group or "", "⚙ Orbital Logistics — depot #", 1, true) then
          for _, filter in pairs(section.filters) do
            if filter.value and key(filter.value) ~= key(sku) then
              case.invariant_errors.foreign_filter = "private mirror copied an item from another force"
            end
          end
        end
      end
    end
    case.verify = function()
      expect_amount(case, "donor", sku, 0)
      expect_amount(case, "warehouse", sku, amount - 50)
      expect_amount(case, "planet", sku, 50)
      check(case.name .. ": own request amount reached warehouse", amount,
        route_amount(case, "donor", "warehouse", sku))
    end
  end
end

local function setup_mixed_and_lifecycle()
  local up = {{name = "steel-plate", quality = "normal"}, {name = "stone", quality = "normal"}}
  local legacy = {{name = "coal", quality = "normal"}, {name = "stone-brick", quality = "normal"}}
  local skus = {normal[1], normal[2], up[1], up[2], legacy[1], legacy[2]}
  local case = new_case("mixed down up and unchanged legacy blocks", skus)
  managed(case, "down", false, normal, 50)
  managed(case, "up", true, up, 50)
  block(case, case.hub, "legacy native [depot:*]", legacy, 50, "planet",
    {import_from = "nauvis", original = true})
  seed_block(case, case.hub, skus, 50)
  target(case, skus)
  planet_cell(case, false)
  case.pad_demand = block(case, case.pad, "all planet requests", skus, 50, nil, {active = false})
  case.output_skus = skus
  case.update = function()
    if not case.opened then open_outputs(case) end
  end
  case.verify = function()
    for index, sku in ipairs(skus) do
      expect_amount(case, "ordinary-recipient", sku, index <= 2 and 0 or 50)
      expect_amount(case, "planet", sku, index <= 2 and 50 or 0)
    end
  end
  local shared = new_case("shared group local active and off cleanup")
  local first = managed(shared, "down", false, normal, 25,
    {multiplier = 2, max = 200, minimum_delivery_count = 7})
  local second_hub = platform(shared, "manually-disabled-member")
  local second = assert(second_hub.get_logistic_sections().add_section(first.group))
  second.multiplier, second.active = 3, false
  shared.originals[#shared.originals + 1] = {
    section = second, slots = {1, 6}, saved = original_state(second, {1, 6}), active = false, managed = true
  }
  shared.cleanup = true
  shared.verify = function()
    check(shared.name .. ": shared group filters remain shared", first.group, second.group)
    check(shared.name .. ": first local multiplier", 2, first.multiplier)
    check(shared.name .. ": second local multiplier", 3, second.multiplier)
  end
end

local function capture(role)
  game.take_screenshot{player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false}
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

local function begin_finish()
  discover_pods()
  for _, case in ipairs(cases) do
    sample(case)
    verify_common(case)
    case.verify()
    if case.cleanup then
      case.owned_section_count = 0
      for _, entity in pairs(case.entities) do
        case.owned_section_count = case.owned_section_count + entity.get_logistic_sections().sections_count
      end
    end
  end
  frozen = true
  remote.call("shm-orbital-ui-tests", "set_enabled", false)
end

local function verify_cleanup()
  for _, case in ipairs(cases) do
    local section_count = 0
    for _, entity in pairs(case.entities) do
      section_count = section_count + entity.get_logistic_sections().sections_count
    end
    check(case.name .. ": off removes private mirrors and guards", case.baseline_sections, section_count)
    check(case.name .. ": off leaves no private logistic groups", case.baseline_groups, #case.force.get_logistic_groups())
    for index, original in ipairs(case.originals) do
      check(case.name .. ": off restores only owned local active " .. index, original.active, original.section.active)
      check(case.name .. ": off preserves complete original block " .. index,
        original.saved, original_state(original.section, original.slots))
    end
    if case.cleanup then
      check(case.name .. ": private sections existed before disable", true, case.owned_section_count > case.baseline_sections)
    end
  end
  remote.call("shm-orbital-ui-tests", "set_enabled", true)
  pass()
end

script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
  safely(function() observe_departure(event) end)
end)
script.on_event(defines.events.on_rocket_launch_ordered, function(event)
  safely(function() observe_rocket(event) end)
end)
script.on_event(defines.events.on_cargo_pod_delivered_cargo, function(event)
  if frozen then return end
  local case = by_force[event.cargo_pod.force.index]
  if case then case.deliveries = case.deliveries + 1 end
end)

script.on_event(defines.events.on_player_created, function(event)
  safely(function()
    assert(not game.simulation, "Transport acceptance must run on an ordinary map")
    assert(script.active_mods["shm-orbital-logistics"], "Production mod is missing")
    assert(not script.active_mods["factorio-test"], "FactorioTest must not participate")
    assert(settings.global[setting].value, "Production controller is disabled")
    player = assert(game.get_player(event.player_index))
    player.gui.screen.add{type = "label", caption = "Production depot hybrid acceptance", ignored_by_interaction = true}.location = {16, 16}
    local suite = options.suite
    assert(suite == "all" or suite == "matrix" or suite == "input" or suite == "safety"
      or suite == "native-minimum", "Unknown depot suite")
    if suite == "all" or suite == "matrix" then setup_matrix() end
    if suite == "all" or suite == "input" then setup_input() end
    if suite == "all" or suite == "safety" then
      setup_refill()
      setup_quality()
      setup_capacity_and_metadata()
      setup_protection()
      setup_conflicts()
      setup_warehouse_exclusion()
      setup_force_isolation()
      setup_mixed_and_lifecycle()
    end
    if suite == "all" or suite == "safety" or suite == "native-minimum" then setup_native_minimum_observation() end
    if suite == "native-minimum" then finish_at = 3300 end
    -- Негативный контроль сохраняет те же положительные ожидания: без донора
    -- matrix/down и input/down обязаны упасть, а не стать инвертированным PASS.
    if options.negative then
      for _, case in ipairs(cases) do
        if case.donor and not case.observation_only then case.donor.providing_to_other_platforms = false end
      end
    end
    for _, case in ipairs(cases) do
      -- Platform-state events can already have prepared real private sections
      -- during setup. The cleanup baseline is PLAYER-owned state only.
      case.baseline_sections, case.baseline_groups = 0, 0
      for _, group in pairs(case.force.get_logistic_groups()) do
        if not string.find(group, "⚙ Orbital Logistics — ", 1, true) then
          case.baseline_groups = case.baseline_groups + 1
        end
      end
      for _, entity in pairs(case.entities) do
        for _, section in pairs(entity.get_logistic_sections().sections) do
          if not string.find(section.group or "", "⚙ Orbital Logistics — ", 1, true) then
            case.baseline_sections = case.baseline_sections + 1
          end
        end
      end
    end
    pass()
    discover_pods()
    for _, case in ipairs(cases) do sample(case) end
    game.speed = 10
    emit{type = "started", scenario = "orbital-depot-production-world"}
  end)
end)

script.on_event(defines.events.on_tick, function()
  if not player or failed then return end
  safely(function()
    age = age + 1
    if not frozen then
      for _, case in ipairs(cases) do if case.update then case.update() end end
      if age % 30 == 0 then
        pass()
        discover_pods()
        for _, case in ipairs(cases) do sample(case) end
      end
    end
    if age == 120 then capture("before")
    elseif age == finish_at then begin_finish()
    elseif age == finish_at + 3 then verify_cleanup()
    elseif age == finish_at + 10 then
      for _, case in ipairs(cases) do
        if case.cleanup then
          check(case.name .. ": re-enable suppresses managed original again", false, case.originals[1].section.active)
          check(case.name .. ": re-enable keeps manually inactive member inactive", false, case.originals[2].section.active)
        end
      end
      emit{type = "result", checks = checks}
    elseif age == finish_at + 30 then capture("after")
    elseif age == finish_at + 31 then emit{type = "complete"} end
  end)
end)
