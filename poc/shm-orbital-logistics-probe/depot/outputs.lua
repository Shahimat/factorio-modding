-- Outbound capability PoC only. Policy applies to a WHOLE filter block.
-- Bootstrap stock is a fixture; actual deliveries must use real cargo pods.
local fixture = require("probe-fixture")
local scenario = {
  name = "orbital-depot-outputs", actions = {},
  capture = {before = 120, after = 3600}, result_at = 3000
}
local cases = {}
local primary = {"iron-plate", "copper-plate"}

local function add_request_block(entity, names, amount, from, label)
  local section = assert(entity.get_logistic_sections().add_section(label))
  for index, name in ipairs(names) do
    section.set_slot(index, {
      value = {type = "item", name = name, quality = "normal", comparator = "="},
      min = amount, request_from = from, import_from = "nauvis"
    })
  end
end

local function wanted(entity, item)
  return math.max(0, 50 - fixture.count(entity, item) - fixture.incoming(entity, item))
end

local function dispatch(case, destination, is_planet)
  local payload = {}
  for item, policy in pairs(case.policies) do
    local allowed = not policy.conflict and (is_planet and policy.direction == "down" or not is_planet and policy.proxy)
    local need = allowed and wanted(destination, item) or 0
    -- Platform requests already in flight are covered, not requested twice.
    if is_planet and policy.proxy and wanted(case.target, item) > 0 then need = 0 end
    local amount = math.min(need, fixture.count(case.source, item))
    if amount > 0 then payload[#payload + 1] = {name = item, count = amount, quality = "normal"} end
  end
  if #payload == 0 then return end
  local pod = case.source.create_cargo_pod()
  if not pod then return end
  local inventory = assert(pod.get_inventory(defines.inventory.cargo_unit))
  local source = fixture.inventory(case.source)
  for destination_slot, stack in ipairs(payload) do
    local remaining = stack.count
    for index = 1, #source do
      local original = source[index]
      if original.valid_for_read and original.name == stack.name and original.quality.name == stack.quality then
        local before = original.count
        inventory[destination_slot].transfer_stack(original, remaining)
        local moved = before - (original.valid_for_read and original.count or 0)
        remaining = remaining - moved
        if remaining == 0 then break end
      end
    end
    assert(remaining == 0, "Native stack transfer did not fit the requested fixture amount")
  end
  pod.cargo_pod_destination = {type = defines.cargo_destination.station, station = destination, transform_launch_products = false}
  case.pods[#case.pods + 1] = pod
  case.dispatches[#case.dispatches + 1] = {destination = is_planet and "planet" or "platform", tick = game.tick, payload = payload}
  for _, stack in ipairs(payload) do
    case.inflight_counted = case.inflight_counted and fixture.incoming(destination, stack.name) >= stack.count
  end
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Whole-block managed depot outbound PoC", ignored_by_interaction = true}.location = {16, 16}
  local specs = {
    {name = "up proxy off", direction = "up", proxy = false, stock = 50},
    {name = "up proxy on", direction = "up", proxy = true, stock = 50},
    {name = "down proxy off", direction = "down", proxy = false, stock = 50},
    {name = "down proxy on scarce", direction = "down", proxy = true, stock = 50},
    {name = "down proxy on enough", direction = "down", proxy = true, stock = 100},
    {name = "two different blocks on one hub", direction = "down", proxy = false, stock = 50, mixed = true},
    {name = "contradictory blocks safe hold candidate", direction = "down", proxy = false, stock = 50, conflict = true}
  }
  for index, spec in ipairs(specs) do
    local force = game.create_force("depot-output-" .. index)
    force.research_all_technologies()
    local source = fixture.platform(force, "managed source " .. index)
    local target = fixture.platform(force, "native requester " .. index)
    local pad = fixture.pad(force, index)
    source.providing_to_other_platforms = true
    add_request_block(source, primary, 50, spec.direction == "down" and "platforms" or "planet", "original whole block")
    local items = {"iron-plate", "copper-plate"}
    local policies = {}
    for _, item in ipairs(primary) do policies[item] = {direction = spec.direction, proxy = spec.proxy, conflict = spec.conflict} end
    if spec.mixed then
      items[#items + 1] = "steel-plate"
      policies["steel-plate"] = {direction = "down", proxy = true}
      add_request_block(source, {"steel-plate"}, 50, "platforms", "second whole block")
    end
    if spec.conflict then add_request_block(source, primary, 50, "planet", "contradictory whole block") end
    local guard = assert(source.get_logistic_sections().add_section("private managed guard"))
    for slot, item in ipairs(items) do
      guard.set_slot(slot, {value = {type = "item", name = item, quality = "normal", comparator = "="}, min = 0, request_from = "all"})
      assert(source.insert{name = item, count = spec.stock} == spec.stock)
    end
    add_request_block(target, items, 50, "platforms", "target demand")
    local retain = assert(target.get_logistic_sections().add_section("retain received cargo"))
    for slot, item in ipairs(items) do
      retain.set_slot(slot, {value = {type = "item", name = item, quality = "normal", comparator = "="}, min = 0, request_from = "all"})
    end
    add_request_block(pad, items, 50, nil, "planet demand")
    cases[#cases + 1] = {
      spec = spec, source = source, target = target, pad = pad, items = items, policies = policies,
      pods = {}, dispatches = {}, inflight_counted = true
    }
  end
end

function scenario.update(age)
  if age < 30 or age % 30 ~= 0 then return end
  for _, case in ipairs(cases) do
    if not case.error then
      local ok, message = pcall(function()
        dispatch(case, case.target, false)
        dispatch(case, case.pad, true)
      end)
      if not ok then case.error = tostring(message) end
    end
  end
end

function scenario.checks()
  local checks = {}
  for _, case in ipairs(cases) do
    local spec = case.spec
    log("DEPOT_OBSERVATION " .. spec.name .. " dispatches " .. helpers.table_to_json(case.dispatches))
    checks[#checks + 1] = {name = spec.name .. ": dispatch API accepted", expected = "none", actual = case.error or "none"}
    checks[#checks + 1] = {name = spec.name .. ": native in-flight counters cover each dispatch", expected = true, actual = case.inflight_counted}
    for _, item in ipairs(case.items) do
      local policy = case.policies[item]
      local expected_platform = not policy.conflict and policy.proxy and 50 or 0
      local expected_planet = not policy.conflict and policy.direction == "down" and math.min(50, spec.stock - expected_platform) or 0
      local remaining = 0
      for _, pod in ipairs(case.pods) do
        if pod.valid then remaining = remaining + pod.get_inventory(defines.inventory.cargo_unit).get_item_count(item) end
      end
      local observed = {source = fixture.count(case.source, item), platform = fixture.count(case.target, item), pad = fixture.count(case.pad, item), pod_stock = remaining}
      log("DEPOT_OBSERVATION " .. spec.name .. " " .. item .. " " .. helpers.table_to_json(observed))
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": platform amount", expected = expected_platform, actual = observed.platform}
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": planet amount", expected = expected_planet, actual = observed.pad}
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": item conservation", expected = spec.stock, actual = observed.source + observed.platform + observed.pad + observed.pod_stock}
      checks[#checks + 1] = {name = spec.name .. " " .. item .. ": no duplicated demand", expected = 0, actual = fixture.incoming(case.target, item) + fixture.incoming(case.pad, item)}
    end
  end
  return checks
end

return scenario
