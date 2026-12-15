local options = require("run-options")
local OWNER, TESTS = "shm-orbital-logistics", "shm-orbital-ui-tests"
local IRON, COPPER = "iron-plate", "copper-plate"
local PLATFORMS = options.platforms or 300
local SATURATED_AT, SETTLE_AT, IDLE_AT, EDIT_AT, MODE_TICKS = 2000, 5600, 6600, 9200, 10080
local RESULT_AT = 2 * MODE_TICKS
local QUOTA, STOCK = 1000, 4000
local SHARED_QUOTA, GROUP, EDIT_INCREASE = 120, "Perf shared iron", 10
local CONTROL_CARGO = 10
local BATCH_SIZE, BATCH_TICKS, ROUNDS = 5, 36, 3
local READS = "shm-orbital-perf-reads"
local LOADING_HUBS, LOADING_REPEATS, LOADING_SAMPLES = 8, 200, 3
local create_planet_stock = require("__shm-orbital-logistics__/tests/e2e/support/planet_stock")
local request_minimum = require("__shm-orbital-logistics__/tests/ui/request-minimum")
local checks = {}
local player, age, failed, force = nil, 0, false, nil
local givers, takers = {}, {}
local drained, introduced = 0, 0
local group_section, window, split = nil, nil, false
local first_ids, second_ids, receivers, suppliers = {}, {}, {}, {}
local loading_hubs, loading_silo, loading_samples, finished = {}, nil, 0, nil
local benchmark_first, editor_input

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
  local id = spec.id or remote.call(TESTS, "debug_assignment_add", player.index, entity.surface.platform.index)
  local items = {}
  for index, entry in ipairs(spec.items or {}) do items[index] = {name = entry[1], min = entry[2]} end
  remote.call(TESTS, "debug_assignment", player.index, entity.surface.platform.index, {
    id = id, name = spec.name, kind = spec.kind, from = spec.from, to = spec.to,
    source = spec.source, supply = spec.supply, proxy = false,
    blocks = spec.blocks or { {active = true, items = items} },
  })
  return id
end

local function group_slot(minimum)
  return {value = {type = "item", name = IRON, quality = "normal", comparator = "="}, min = minimum}
end

local function participants(action)
  for index, entity in ipairs(givers) do action(entity, true, index) end
  for index, entity in ipairs(takers) do action(entity, false, index) end
end

local function configure_quotas(restore)
  if not restore then group_section.set_slot(1, group_slot(split and 40 or SHARED_QUOTA)) end
  participants(function(entity, giver, index)
    local platform, unit = entity.surface.platform, entity.unit_number
    local kind = giver and "transport" or "reserve"
    if not giver and not restore and index % 2 == 0 then kind = "depot" end
    local spec = {id = first_ids[unit], kind = kind, name = "A", supply = "platform",
      source = restore and "platforms" or "any", from = giver and {fulgora = true} or {nauvis = true},
      to = giver and {nauvis = true} or nil}
    if restore then
      remote.call(TESTS, "debug_assignment_remove", player.index, platform.index, second_ids[unit])
      spec.items = {{IRON, QUOTA}}
    else
      spec.blocks = {}
      if split then spec.blocks[1] = {active = true, items = {{name = IRON, min = 60}}} end
      if index == 1 then
        spec.blocks[#spec.blocks + 1] = {active = true, items = {
          {name = IRON, min = split and 40 or SHARED_QUOTA}, {name = COPPER, min = CONTROL_CARGO},
        }}
      else
        spec.blocks[#spec.blocks + 1] = {active = true, group = GROUP}
      end
    end
    first_ids[unit] = assign(entity, spec)
    if split and not restore then
      spec.id, spec.name, spec.blocks, spec.items = nil, "B", nil, {{IRON, 20}}
      second_ids[unit] = assign(entity, spec)
    end
  end)
end

local function build()
  force = game.create_force("perf")
  force.research_all_technologies()
  player.force = force
  for index = 1, PLATFORMS do
    if index % 2 == 1 then
      local giver = hub("giver", index)
      assert(inventory(giver).insert{name = IRON, quality = "normal", count = STOCK} == STOCK, "Giver stock did not fit")
      introduced = introduced + STOCK
      givers[#givers + 1] = giver
      suppliers[giver.unit_number] = true
    else
      local taker = hub("taker", index)
      assert(inventory(taker).insert{name = IRON, count = SHARED_QUOTA} == SHARED_QUOTA)
      introduced = introduced + SHARED_QUOTA
      takers[#takers + 1] = taker
      receivers[taker.unit_number] = true
    end
  end
  local position = assert(player.surface.find_non_colliding_position("requester-chest", player.position, 32, 1))
  for _, control in ipairs({givers[1], takers[1]}) do
    assert(inventory(control).insert{name = COPPER, count = CONTROL_CARGO} == CONTROL_CARGO)
  end
  local editor = assert(player.surface.create_entity{name = "requester-chest", position = position, force = force})
  group_section = assert(editor.get_logistic_sections().add_section(GROUP))
  group_section.active = false
  configure_quotas(false)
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
end

local function withdraw(first, last)
  local removed = 0
  for index = first, last do
    removed = removed + inventory(takers[index]).remove{name = IRON, quality = "normal", count = SHARED_QUOTA}
  end
  drained = drained + removed
  return removed
end

local function scheduled_demand(offset)
  if offset % BATCH_TICKS ~= 0 then return end
  local batch, batches_per_round = offset / BATCH_TICKS, math.ceil(#takers / BATCH_SIZE)
  if batch >= ROUNDS * batches_per_round then return end
  local first = batch % batches_per_round * BATCH_SIZE + 1
  window.withdrawn = window.withdrawn + withdraw(first, math.min(first + BATCH_SIZE - 1, #takers))
end

local function ledger()
  local physical, copper = drained, 0
  participants(function(entity)
    local inv = inventory(entity)
    physical = physical + inv.get_item_count(IRON)
    copper = copper + inv.get_item_count(COPPER)
  end)
  for _, surface in pairs(game.surfaces) do
    for _, pod in pairs(surface.find_entities_filtered{type = "cargo-pod"}) do
      local cargo = pod.get_inventory(defines.inventory.cargo_unit)
      physical = physical + cargo.get_item_count(IRON)
      copper = copper + cargo.get_item_count(COPPER)
    end
  end
  return physical, copper
end

local function capture(role)
  game.take_screenshot{player = player, path = "ui-test/" .. role .. ".png",
    show_gui = true, force_render = true, anti_alias = false}
  game.set_wait_for_screenshots_to_finish()
  emit{type = "capture", role = role}
end

local function correct_quotas(label, linked_minimum)
  local linked, controls = 0, 0
  participants(function(entity, giver, index)
    local expected = index == 1 and SHARED_QUOTA or linked_minimum
    local active, prepared = request_minimum(entity, IRON, "normal", giver and "fulgora" or "nauvis")
    if prepared == expected and active == (giver and 0 or expected) then
      if index == 1 then controls = controls + 1 else linked = linked + 1 end
    end
  end)
  check(label .. ": linked hubs have the expected active and prepared planetary minimum of " .. linked_minimum, PLATFORMS - 2, linked)
  check(label .. ": the unlinked supplier and recipient keep the original minimum of " .. SHARED_QUOTA, 2, controls)
end

local function slot_writes()
  local total = 0
  participants(function(entity)
    local writes = remote.call(TESTS, "debug_slot_writes", entity.unit_number)
    total = total + writes.set + writes.clear
  end)
  return total
end

local function window_name(kind)
  local method = options.perf_replay == "split_manual_edit" and "manual_" or ""
  return (split and "split_" or "") .. method .. kind
end

local function start_window(kind)
  local name = window_name(kind)
  window = {name = name, kind = kind, first = game.tick + 1, launches = 0, served = {}, payload = 0, copper = 0,
    wrong = 0, partial = 0, withdrawn = 0}
  if kind == "edit" then window.edits = {} end
  slot_writes()
  if kind == "saturated" or kind == "idle" then
    remote.call(READS, "start", force.name .. "/nauvis", #takers)
  else
    remote.call(READS, "start")
  end
  remote.call(TESTS, "perf_window", name)
  remote.call(TESTS, "perf_start")
end

local function stop_samples()
  remote.call(TESTS, "perf_stop")
  window.stock, window.incoming, window.rotation = remote.call(READS, "stop")
  window.last = game.tick
end

local function end_window()
  if not window.last then stop_samples() end
  local writes, served, three = slot_writes(), 0, 0
  for _, pods in pairs(window.served) do
    served = served + 1
    if pods == ROUNDS then three = three + 1 end
  end
  local label = window.name
  local rotation = window.rotation
  local trace = ""
  if rotation then
    trace = " cursor=" .. rotation.first .. ":" .. rotation.next .. " passes=" .. rotation.passes .. " visits=" .. rotation.visits
      .. " short=" .. rotation.short .. " shortAtCap=" .. rotation.short_at_cap .. " plans=" .. rotation.plans
      .. " incomingMismatchPasses=" .. rotation.incoming_mismatches .. " stockMismatchPasses=" .. rotation.stock_mismatches
  end
  log("OL_PERF_COUNTS " .. label .. " first=" .. window.first .. " last=" .. window.last
    .. " stock=" .. window.stock .. " incoming=" .. window.incoming .. " writes=" .. writes
    .. " pods=" .. window.launches .. " plates=" .. window.payload .. " copper=" .. window.copper .. " served=" .. served .. trace)
  local iron, copper = ledger()
  check(label .. ": physical iron conservation including stock drained by the fixture and actual pods", introduced, iron)
  check(label .. ": control copper conserved on the physical hubs and pods", 2 * CONTROL_CARGO, copper)
  check(label .. ": all departures run from the same suppliers to the designated recipients", 0, window.wrong)
  if window.kind == "saturated" then
    check(label .. ": the counters observed real stock and incoming reads while dispatching", true, window.stock > 0 and window.incoming > 0)
    check(label .. ": exactly three deliveries per recipient in the paced work stream", #takers, three)
    check(label .. ": the saturated dispatcher stayed within its pod budget", true,
      window.launches > 0 and window.launches <= (SETTLE_AT - SATURATED_AT) / 10 * 6 + 1)
    check(label .. ": no partial or oversized pod", 0, window.partial)
    check(label .. ": equal physical demand actually withdrawn from full recipients", SHARED_QUOTA * ROUNDS * #takers, window.withdrawn)
    check(label .. ": same physical freight in both saturated windows", SHARED_QUOTA * ROUNDS * #takers, window.payload)
  else
    if window.kind == "edit" then
      check(label .. ": a single copper shipment between the two controls and no iron shipment",
        "1/10/0", window.launches .. "/" .. window.copper .. "/" .. window.payload)
      check(label .. ": the unlinked supplier sent to the unlinked recipient before the last physical quota rewrite", true,
        window.control_tick ~= nil and window.last_rewrite ~= nil and window.control_tick < window.last_rewrite)
      log("OL_PERF_CONTROL " .. label .. " departure=" .. tostring(window.control_tick) .. " last-rewrite=" .. tostring(window.last_rewrite))
    else
      check(label .. ": no pod for a satisfied recipient", 0, window.launches)
      check(label .. ": the unlinked recipient holds its own copper quota", CONTROL_CARGO, inventory(takers[1]).get_item_count(COPPER))
    end
    local expected_stock = window.kind == "idle" and SHARED_QUOTA or SHARED_QUOTA + EDIT_INCREASE
    local full = 0
    for _, entity in ipairs(takers) do
      if count(entity) == expected_stock then full = full + 1 end
    end
    check(label .. ": every recipient keeps its measured stock of " .. expected_stock, #takers, full)
  end
  if window.kind == "edit" or window.kind == "post_edit" then
    correct_quotas(label, SHARED_QUOTA + EDIT_INCREASE)
  else
    correct_quotas(label, SHARED_QUOTA)
  end
  if window.kind == "edit" then
    check(label .. ": editing the shared group updated real hub slots", true, writes > 0)
    local observed = 0
    for tick = window.first, window.last do
      local edits = window.edits[tick]
      if edits then
        observed = observed + edits.slots
        log("OL_PERF_EDIT_WRITES " .. label .. " tick=" .. tick .. " hubs=" .. edits.hubs .. " slots=" .. edits.slots)
      end
    end
    check(label .. ": per-tick native hub slot events account for all measured writes", writes, observed)
  else
    check(label .. ": stable quotas write no hub slots", 0, writes)
  end
  window = nil
end

local function edit_shared_group()
  local minimum = (split and 40 or SHARED_QUOTA) + EDIT_INCREASE
  local slot = group_slot(minimum)
  local board = {{name = IRON, quality = "normal", min = minimum, pos = 1}}
  local profiler = helpers.create_profiler()
  if options.perf_replay == "split_manual_edit" then
    remote.call(TESTS, "debug_board_set", editor_input.player, editor_input.platform, editor_input.id, editor_input.block, board)
  else
    group_section.set_slot(1, slot)
  end
  profiler.stop()
  log({"", "OL_PERF group-edit " .. window.name .. " total=", profiler, " tick=" .. game.tick})
  check(window.name .. ": the native shared group holds the new value after the command", minimum, group_section.get_slot(1).min)
  assert(inventory(takers[1]).remove{name = COPPER, count = CONTROL_CARGO} == CONTROL_CARGO)
  assert(inventory(givers[1]).insert{name = COPPER, count = CONTROL_CARGO} == CONTROL_CARGO)
end

local function linked_editor()
  local index = takers[2].surface.platform.index
  local rows = remote.call(TESTS, "debug_blocks", index)
  local initial = GROUP .. "|true|false|" .. IRON .. "|normal@1/" .. (split and 40 or SHARED_QUOTA)
  for row in rows:gmatch("[^\n]+") do
    local id, blocks = row:match("^(%d+):(.*)$")
    local index_in_row = 0
    for block in blocks:gmatch("[^;]+") do
      index_in_row = index_in_row + 1
      if block == initial then
        return {player = assert(force.players[1]).index, platform = index, id = tonumber(id), block = index_in_row}
      end
    end
  end
  error("The selected participant has no active editor block with the initial group minimum: " .. rows)
end

local function save_edit_world()
  local name = split and "split_edit" or "edit"
  storage.edit_save = {split = split, section = group_section, givers = givers, takers = takers,
    introduced = introduced, drained = drained}
  game.auto_save("orbital-" .. name)
  log("OL_PERF_SAVE " .. name)
end

local function benchmark_edit(event)
  local saved = storage.edit_save
  if not benchmark_first then
    benchmark_first = event.tick
    split, group_section = saved.split, saved.section
    force, givers, takers = game.forces.perf, saved.givers, saved.takers
    assert(options.perf_replay == window_name("edit"), "The saved quota layout does not match the requested replay")
    editor_input = linked_editor()
    introduced, drained = saved.introduced, saved.drained
    participants(function(entity, giver)
      if giver then suppliers[entity.unit_number] = true else receivers[entity.unit_number] = true end
    end)
    for _, entity in ipairs(takers) do
      local added = inventory(entity).insert{name = IRON, quality = "normal", count = EDIT_INCREASE}
      assert(added == EDIT_INCREASE, "Could not reserve equal physical stock for the mass edit")
      introduced = introduced + added
    end
    log("OL_PERF_BENCH " .. window_name("edit") .. " first=" .. benchmark_first)
  end
  local offset = event.tick - benchmark_first
  if offset == options.perf_warmup - 1 then
    local members = #assert(force.get_logistic_group(GROUP)).members
    check("the shared group has 298 platform links and the native editor", PLATFORMS - 2 + 1, members)
    correct_quotas("before mass edit", SHARED_QUOTA)
    start_window("edit")
  elseif offset == options.perf_warmup + 5 then
    edit_shared_group()
  elseif offset == options.perf_warmup + options.perf_ticks - 1 then
    stop_samples()
  elseif offset == options.perf_warmup + options.perf_ticks then
    end_window()
    start_window("post_edit")
  elseif offset == options.perf_warmup + 2 * options.perf_ticks then
    stop_samples()
  elseif offset == options.perf_warmup + 2 * options.perf_ticks + 1 then
    end_window()
    local name = window_name("edit")
    local verified = true
    for _, result in ipairs(checks) do
      if result.expected ~= result.actual then
        verified = false
        log("OL_PERF_BENCH " .. name .. " failed: " .. result.name .. ": expected " .. tostring(result.expected) .. ", got " .. tostring(result.actual))
      end
    end
    if verified then log("OL_PERF_BENCH " .. name .. " verified") end
  end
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
  if not window or window.last then return end
  local pod = event.cargo_pod
  local origin, destination = pod.cargo_pod_origin, pod.cargo_pod_destination.station
  window.launches = window.launches + 1
  local cargo = pod.get_inventory(defines.inventory.cargo_unit)
  local amount = cargo.get_item_count{name = IRON, quality = "normal"}
  local copper = cargo.get_item_count{name = COPPER, quality = "normal"}
  window.payload = window.payload + amount
  window.copper = window.copper + copper
  if copper == CONTROL_CARGO and origin == givers[1] and destination == takers[1] then window.control_tick = game.tick end
  if amount ~= SHARED_QUOTA then window.partial = window.partial + 1 end
  if origin and suppliers[origin.unit_number] and destination and receivers[destination.unit_number] then
    window.served[destination.unit_number] = (window.served[destination.unit_number] or 0) + 1
  else
    window.wrong = window.wrong + 1
  end
end)

script.on_event(defines.events.on_entity_logistic_slot_changed, function(event)
  if not window or not window.edits or window.last then return end
  local section = event.section
  local hub = section and section.valid and section.owner
  if not hub or not hub.valid or hub.type ~= "space-platform-hub" then return end
  window.last_rewrite = event.tick
  local edits = window.edits[event.tick]
  if not edits then
    edits = {units = {}, hubs = 0, slots = 0}
    window.edits[event.tick] = edits
  end
  if not edits.units[hub.unit_number] then
    edits.units[hub.unit_number] = true
    edits.hubs = edits.hubs + 1
  end
  edits.slots = edits.slots + 1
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

script.on_event(defines.events.on_tick, function(event)
  if not player then
    if storage.edit_save then benchmark_edit(event) end
    return
  end
  if failed then return end
  safely(function()
    age = age + 1
    local phase = split and age - MODE_TICKS or age
    if age % 30 == 0 and age < RESULT_AT then maintain() end
    if age == 120 then capture("before")
    elseif phase == 300 then
      check((split and "split" or "single") .. ": identical warm-up withdrawal", SHARED_QUOTA * #takers, withdraw(1, #takers))
    elseif phase == SATURATED_AT then start_window("saturated")
    elseif phase == SETTLE_AT then end_window()
    elseif phase == IDLE_AT then start_window("idle")
    elseif phase == EDIT_AT then
      end_window()
      save_edit_world()
    elseif age == MODE_TICKS then
      split = true
      configure_quotas(false)
    elseif age == RESULT_AT then
      configure_quotas(true)
      micro()
      check("platforms with assignments created", PLATFORMS, #givers + #takers)
      upgrade_cost()
      recover_cost()
      start_loading()
    elseif age > RESULT_AT and not finished and age % 10 == 0 then sample_loading()
    elseif finished and age == finished + 30 then capture("after")
    elseif finished and age == finished + 31 then emit{type = "complete"}
    end
    if window and window.kind == "saturated" then scheduled_demand(phase - SATURATED_AT) end
    if window and game.tick % 10 == 1 then remote.call(READS, "sample_rotation") end
  end)
end)
