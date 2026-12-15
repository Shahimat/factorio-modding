local options = require("run-options")
local OWNER, TESTS = "shm-orbital-logistics", "shm-orbital-ui-tests"
local IRON = "iron-plate"
local PLATFORMS = options.platforms or 300
local SATURATED_AT, SETTLE_AT, IDLE_AT, RESULT_AT = 2000, 5600, 6600, 9200
local QUOTA, STOCK = 1000, 4000
local LOADING_HUBS, LOADING_REPEATS, LOADING_SAMPLES = 8, 200, 3
local create_planet_stock = require("__shm-orbital-logistics__/tests/e2e/support/planet_stock")
local checks = {}
local player, age, failed, force = nil, 0, false, nil
local givers, takers = {}, {}
local launched, launched_idle, drained, introduced = 0, 0, 0, 0
local served = {}
local loading_hubs, loading_silo, loading_samples, finished = {}, nil, 0, nil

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
    emit{type = "error", source = "perf-world", message = tostring(message)}
  end
end

local function inventory(entity)
  return assert(entity.get_inventory(entity.type == "cargo-landing-pad"
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main))
end

local function count(entity)
  return inventory(entity).get_item_count{name = IRON, quality = "normal"}
end

local function hub(role, index, owner)
  local platform = assert((owner or force).create_space_platform{
    name = "perf " .. role .. " " .. index, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  local value = assert(platform.hub)
  value.destructible = false
  value.request_missing_construction_materials = false
  value.providing_to_other_platforms = false
  value.get_inventory(defines.inventory.hub_main).clear()
  local sections = value.get_logistic_sections()
  for position = sections.sections_count, 1, -1 do
    if sections.get_section(position).is_manual then sections.remove_section(position) end
  end
  return value
end

local function assign(entity, spec)
  local id = remote.call(TESTS, "debug_assignment_add", player.index, entity.surface.platform.index)
  local items = {}
  for index, entry in ipairs(spec.items) do items[index] = {name = entry[1], min = entry[2]} end
  remote.call(TESTS, "debug_assignment", player.index, entity.surface.platform.index, {
    id = id, name = spec.name, kind = spec.kind, from = spec.from, to = spec.to,
    source = spec.source, supply = spec.supply, proxy = false,
    blocks = { {active = true, items = items} },
  })
end

local function build()
  force = game.create_force("perf")
  force.research_all_technologies()
  player.force = force
  for index = 1, PLATFORMS do
    if index % 2 == 1 then
      local giver = hub("giver", index)
      assign(giver, {name = "giver", kind = "transport", source = "platforms", from = {fulgora = true}, to = {nauvis = true},
        items = {{IRON, QUOTA}}})
      assert(inventory(giver).insert{name = IRON, quality = "normal", count = STOCK} == STOCK, "Giver stock did not fit")
      introduced = introduced + STOCK
      givers[#givers + 1] = giver
    else
      local taker = hub("taker", index)
      assign(taker, {name = "taker", kind = "reserve", source = "platforms", from = {}, items = {{IRON, QUOTA}}})
      takers[#takers + 1] = taker
    end
  end
  remote.call(OWNER, "pass")
end

local function maintain()
  for _, giver in ipairs(givers) do
    local inv = inventory(giver)
    local missing = STOCK - inv.get_item_count(IRON)
    if missing > 0 then
      introduced = introduced + inv.insert{name = IRON, quality = "normal", count = missing}
    end
  end
  if age < SETTLE_AT then
    for _, taker in ipairs(takers) do
      local inv = inventory(taker)
      local on_hub = inv.get_item_count(IRON)
      if on_hub > 0 then
        drained = drained + inv.remove{name = IRON, count = on_hub}
      end
    end
  end
end

local function ledger()
  local physical = drained
  for _, entity in ipairs(givers) do physical = physical + count(entity) end
  for _, entity in ipairs(takers) do physical = physical + count(entity) end
  for _, surface in pairs(game.surfaces) do
    for _, pod in pairs(surface.find_entities_filtered{type = "cargo-pod"}) do
      physical = physical + pod.get_inventory(defines.inventory.cargo_unit).get_item_count(IRON)
    end
  end
  return physical
end

local function capture(role)
  game.take_screenshot{player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false}
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

local function served_count()
  local total = 0
  for _ in pairs(served) do total = total + 1 end
  return total
end

local function micro()
  local platform = takers[1].surface.platform
  local hub = takers[1]
  local sink = 0
  local function run(kind, body)
    local profiler = helpers.create_profiler(true)
    profiler.restart()
    for _ = 1, 1000 do sink = sink + (body() or 0) end
    profiler.stop()
    log({ '', 'OL_PERF ' .. kind .. ' micro total=', profiler })
  end
  run('micro-index', function() return platform.index end)
  run('micro-hub-valid', function() return hub.valid and 1 or 0 end)
  run('micro-platform-valid', function() return platform.valid and 1 or 0 end)
  run('micro-platform-hub', function() return platform.hub ~= nil and 1 or 0 end)
  run('micro-space-location', function() return platform.space_location ~= nil and 1 or 0 end)
  run('micro-hub-flag', function() return hub.providing_to_other_platforms and 1 or 0 end)
  remote.call(TESTS, 'debug_apply_cost', takers[1].unit_number, 1000)
end

local function timed(kind, body)
  collectgarbage('collect')
  local profiler = helpers.create_profiler(true)
  profiler.restart()
  local ok, message = pcall(body)
  profiler.stop()
  log({ '', 'OL_PERF ' .. kind .. ' once total=', profiler, ok and ' ok' or ' ' .. tostring(message) })
  return ok
end

local function scheme_left()
  local named, marked = 0, 0
  local function count_hub(entity)
    local sections = entity.get_logistic_sections()
    for position = 1, sections.sections_count do
      local section = sections.get_section(position)
      if section.group ~= '' then named = named + 1 end
      local slot = section.get_slot(1)
      local value = slot and slot.value
      if value and value.type == 'virtual' and slot.min >= 2 ^ 29 then marked = marked + 1 end
    end
  end
  for _, entity in ipairs(givers) do count_hub(entity) end
  for _, entity in ipairs(takers) do count_hub(entity) end
  return named .. "/" .. marked
end

local function upgrade_cost()
  local stock = {name = "stock", kind = "reserve", source = "planet", from = {nauvis = true, fulgora = true},
    items = {{"copper-plate", QUOTA}, {"steel-plate", 500}}}
  for _, list in ipairs({givers, takers}) do
    for _, entity in ipairs(list) do assign(entity, stock) end
  end
  local total = 4 * (#givers + #takers)
  local dressed = remote.call(TESTS, "debug_v2_dress_all")
  local before = scheme_left()
  local cleaned = timed("upgrade-cleanup", function() return remote.call(TESTS, "debug_cleanup_run") end)
  local after = scheme_left()
  local rewritten = timed("upgrade-rewrite", function() remote.call(TESTS, "debug_migrate") end)
  local redressed = remote.call(TESTS, "debug_v2_dress_all")
  local migrated = timed("upgrade-migrate", function() remote.call(TESTS, "debug_migrate") end)
  check("every section of the platforms takes the name of the old scheme", total .. "/" .. total, dressed .. "/" .. redressed)
  check("before the cleanup every section carries a service name, after it none and every one a marker",
    total .. "/0|0/" .. total, before .. "|" .. after)
  check("the one-time cleanup and the two migrations finished", "true/true/true",
    tostring(cleaned) .. "/" .. tostring(rewritten) .. "/" .. tostring(migrated))
  check("the migration ends with the same nameless marked sections", "0/" .. total, scheme_left())
end

local function recover_cost()
  local plain = remote.call(TESTS, "debug_recover_cost", "plain", PLATFORMS, 200)
  for _, list in ipairs({givers, takers}) do
    for _, entity in ipairs(list) do
      remote.call(TESTS, "debug_group", player.index, entity.surface.platform.index, 1, 1, "Perf stock", false)
    end
  end
  local linked = remote.call(TESTS, "debug_recover_cost", "linked", PLATFORMS, 200)
  check("the cost probe reads the same platforms before and after their first assignments are linked to one vanilla group",
    "0/" .. PLATFORMS, plain .. "/" .. linked)
  local group = assert(player.force.get_logistic_group("Perf stock"))
  check("rechecking 300 links to the same group never collapses or duplicates their memberships", PLATFORMS, #group.members)
end

local function loading_cost(label, expected)
  local first, warm, group = remote.call(TESTS, "debug_loading_cost", label, loading_hubs, LOADING_REPEATS)
  check("loading " .. label .. ": fresh and repeated reads of one hub and the warm group at tick " .. age,
    expected .. "/" .. expected .. "/" .. expected, first .. "/" .. warm .. "/" .. group)
end

local function start_loading()
  local owner = game.create_force("perf-rocket")
  owner.research_all_technologies()
  for index = 1, LOADING_HUBS do loading_hubs[index] = hub("rocket", index, owner) end
  local section = assert(loading_hubs[1].get_logistic_sections().add_section())
  section.set_slot(1, { value = { type = "item", name = IRON, quality = "normal", comparator = "=" },
    min = QUOTA, request_from = "planet", import_from = "nauvis" })
  loading_cost("no-silo", 0)
  local provider, silo, port = create_planet_stock(owner)
  assert(provider.insert{name = IRON, count = 2 * QUOTA} == 2 * QUOTA)
  port.get_inventory(defines.inventory.roboport_robot).insert{name = "logistic-robot", count = 8}
  silo.rocket_parts = silo.prototype.rocket_parts_required
  loading_silo = silo
end

local function sample_loading()
  if loading_silo.transitional_request_target == loading_hubs[1].surface.platform then
    local staged = loading_silo.get_inventory(defines.inventory.rocket_silo_rocket).get_item_count(IRON)
    local robots = 0
    local point = loading_silo.get_logistic_point(defines.logistic_member_index.rocket_silo_requester)
    for _, stack in pairs(point.targeted_items_deliver) do
      if stack.name == IRON and stack.quality == "normal" then robots = robots + stack.count end
    end
    if staged > 0 then
      loading_samples = loading_samples + 1
      loading_cost("active-" .. loading_samples, staged + robots)
    end
  end
  if loading_samples == LOADING_SAMPLES or age >= RESULT_AT + 3000 then
    check("the microbenchmark sampled a real automatic order on distinct ticks", LOADING_SAMPLES, loading_samples)
    emit{type = "result", checks = checks}
    finished = age
  end
end

script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
  if age >= SATURATED_AT and age < SETTLE_AT then
    launched = launched + 1
    local destination = event.cargo_pod.cargo_pod_destination.station
    if destination and destination.valid then served[destination.unit_number] = true end
  end
  if age >= IDLE_AT then launched_idle = launched_idle + 1 end
end)

script.on_event(defines.events.on_player_created, function(event)
  safely(function()
    assert(not game.simulation, "The perf probe must run on an ordinary map")
    assert(script.active_mods[OWNER], "Production mod is missing")
    assert(script.active_mods["shm-ui-test-engine"], "The ui-test-engine with the mod's test adapter is missing")
    player = assert(game.get_player(event.player_index))
    player.gui.screen.add{type = "label", caption = "Perf probe: " .. PLATFORMS .. " platforms with assignments", ignored_by_interaction = true}.location = {16, 16}
    build()
    game.speed = 10
    emit{type = "started", scenario = "orbital-assignments-perf-world"}
  end)
end)

script.on_event(defines.events.on_tick, function()
  if not player or failed then return end
  safely(function()
    age = age + 1
    if age % 30 == 0 and age < RESULT_AT then maintain() end
    if age == 120 then capture("before")
    elseif age == SATURATED_AT then
      remote.call(TESTS, "perf_window", "saturated")
      remote.call(TESTS, "perf_start")
    elseif age == SETTLE_AT then
      remote.call(TESTS, "perf_window", "settle")
    elseif age == IDLE_AT then
      remote.call(TESTS, "perf_window", "idle")
    elseif age == RESULT_AT then
      remote.call(TESTS, "perf_stop")
      micro()
      check("platforms with assignments created", PLATFORMS, #givers + #takers)
      check("the saturated dispatcher launched pods", true, launched > 0)
      check("the saturated dispatcher stayed within its pod budget", true, launched <= (SETTLE_AT - SATURATED_AT) / 10 * 6 + 1)
      check("the saturated dispatcher rotated over every recipient", #takers, served_count())
      check("the idle dispatcher launched no pod", 0, launched_idle)
      check("physical iron conservation", introduced, ledger())
      upgrade_cost()
      recover_cost()
      start_loading()
    elseif age > RESULT_AT and not finished and age % 10 == 0 then sample_loading()
    elseif finished and age == finished + 30 then capture("after")
    elseif finished and age == finished + 31 then emit{type = "complete"}
    end
  end)
end)
