-- Замер бюджета тика настоящего мода (behavior
-- orbital-dispatcher-fits-tick-budget): N платформ с назначениями на одной
-- орбите, насыщенный диспетчер — каждый проход уходит бюджет капсул — и
-- холостой — получатели полны. Здесь только fixture и наблюдение: мод
-- работает своими обработчиками, стенд лишь оборачивает их профилировщиком
-- (dev-only perf_start адаптера) и читает строки OL_PERF из журнала.
-- Назначения создаются production-путём мода, получатели разгружаются
-- скриптом, чтобы спрос не иссякал, а поставщики пополняются — диспетчер
-- ограничен бюджетом капсул, а не товаром; доставленный товар скрипт
-- не вставляет.
local options = require("run-options")
local OWNER, TESTS = "shm-orbital-logistics", "shm-orbital-ui-tests"
local IRON = "iron-plate"
local PLATFORMS = options.platforms or 300
local SATURATED_AT, SETTLE_AT, IDLE_AT, RESULT_AT = 2000, 5600, 6600, 9200
local QUOTA, STOCK = 1000, 4000
local checks = {}
local player, age, failed, force = nil, 0, false, nil
local givers, takers = {}, {}
local launched, launched_idle, drained, introduced = 0, 0, 0, 0
local served = {}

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

local function hub(role, index)
  local platform = assert(force.create_space_platform{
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

--- Назначение production-путём мода (dev-only адаптер), предметы — {{имя, минимум}}.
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
      -- A transport that may give iron here and holds a large stock.
      local giver = hub("giver", index)
      assign(giver, {name = "giver", kind = "transport", source = "platforms", from = {fulgora = true}, to = {nauvis = true},
        items = {{IRON, QUOTA}}})
      assert(inventory(giver).insert{name = IRON, quality = "normal", count = STOCK} == STOCK, "Giver stock did not fit")
      introduced = introduced + STOCK
      givers[#givers + 1] = giver
    else
      -- A reserve that keeps taking iron by pods.
      local taker = hub("taker", index)
      assign(taker, {name = "taker", kind = "reserve", source = "platforms", from = {}, items = {{IRON, QUOTA}}})
      takers[#takers + 1] = taker
    end
  end
  remote.call(OWNER, "pass")
end

--- Раз в 30 тиков: поставщики дополняются до STOCK в обоих окнах —
--- диспетчер ограничен бюджетом капсул, а не товаром; в насыщенном окне
--- получатели разгружаются, чтобы спрос не иссякал, в холостом они полны.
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

--- Число разных получателей насыщенного окна.
local function served_count()
  local total = 0
  for _ in pairs(served) do total = total + 1 end
  return total
end

--- Стоимость отдельных обращений к API на 1000 повторов (микро-замеры):
--- чтобы по шагам прохода было видно, какое чтение платит за себя.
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
  log({ '', 'OL_PERF micro-sink sink=', sink })
end

script.on_event(defines.events.on_cargo_pod_started_ascending, function(event)
  if age >= SATURATED_AT and age < SETTLE_AT then
    launched = launched + 1
    -- Чередование: получатели насыщенного окна — по месту назначения капсулы.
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
      emit{type = "result", checks = checks}
    elseif age == RESULT_AT + 30 then capture("after")
    elseif age == RESULT_AT + 31 then emit{type = "complete"}
    end
  end)
end)
