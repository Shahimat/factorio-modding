local IRON = require("incoming-options").iron
local ITEM = IRON and "iron-plate" or "electronic-circuit"
local ROCKET_LOAD = IRON and 1000 or 2000
local NORMAL = {name = ITEM, quality = "normal"}
local RARE = {name = ITEM, quality = "rare"}
local OUT = "incoming/"
local HUB_POINT = defines.logistic_member_index.space_platform_hub_requester
local SILO_POINT = defines.logistic_member_index.rocket_silo_requester
local TRANSITIONAL = defines.logistic_section_type.transitional_request_controlled
local world = {}
local s

local function counts(inventory)
  if inventory then return {inventory.get_item_count(NORMAL), inventory.get_item_count(RARE)} end
  return {0, 0}
end

local function entries(list)
  local normal, rare = 0, 0
  for _, item in pairs(list or {}) do
    if item.name == ITEM then
      if item.quality == "normal" then normal = normal + item.count end
      if item.quality == "rare" then rare = rare + item.count end
    end
  end
  return {normal, rare}
end

local function request(section, slot, quality, count)
  section.set_slot(slot, {value = {type = "item", name = ITEM, quality = quality, comparator = "="},
    min = count, request_from = "planet", import_from = "nauvis"})
end

local function station(name, minimum)
  local platform = assert(s.force.create_space_platform{
    name = name, planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  local hub = assert(platform.hub)
  local sections = hub.get_logistic_sections()
  for n = sections.sections_count, 1, -1 do
    if sections.get_section(n).is_manual then sections.remove_section(n) end
  end
  local section = assert(sections.add_section(name))
  request(section, 1, "normal", minimum)
  request(section, 2, "rare", 0)
  local main = hub.get_inventory(defines.inventory.hub_main)
  main.clear()
  return {platform = platform, hub = hub, section = section, main = main, point = hub.get_logistic_point(HUB_POINT)}
end

local function open_hub(station)
  s.player.set_controller{type = defines.controllers.remote, surface = station.hub.surface, position = station.hub.position}
  s.player.opened = station.hub
  assert(s.player.opened == station.hub)
end

local function make_ground(cell, origin, quality)
  local surface = game.planets.nauvis.surface
  surface.request_to_generate_chunks({origin, 256}, 2)
  surface.force_generate_chunk_requests()
  for _, entity in pairs(surface.find_entities_filtered{area = {{origin - 17, 237}, {origin + 27, 281}}}) do
    assert(entity.force.name == "neutral" or entity.force.name == "enemy")
    entity.destroy()
  end
  local tiles = {}
  for x = origin - 17, origin + 27 do
    for y = 237, 281 do tiles[#tiles + 1] = {name = "foundation", position = {x, y}} end
  end
  surface.set_tiles(tiles)
  local function spawn(name, x, y)
    return assert(surface.create_entity{name = name, force = s.force, position = {origin + x, 256 + y}}, name)
  end
  local power = spawn("electric-energy-interface", 12, 20)
  power.electric_interface_mode = defines.electric_interface_mode.primary_output
  power.power_usage = 0
  power.power_production = 20000000
  spawn("substation", -8, 0)
  spawn("substation", 8, 0)
  spawn("substation", 8, 14)
  cell.port = spawn("roboport", 7, 4)
  cell.port.energy = 100000000
  cell.provider = spawn("passive-provider-chest", 22.5, 3.5)
  cell.silo = spawn("rocket-silo", 0.5, 0.5)
  cell.silo.use_transitional_requests = true
  cell.source = cell.silo.get_logistic_point(SILO_POINT)
  assert(cell.provider.insert{name = ITEM, quality = quality, count = ROCKET_LOAD} == ROCKET_LOAD)
end

local function bots(count, speed, bonus)
  local inv = s.port.get_inventory(defines.inventory.roboport_robot)
  inv.clear()
  assert(inv.insert{name = "logistic-robot", count = count} == count)
  s.force.worker_robots_speed_modifier = speed
  s.force.worker_robots_storage_bonus = bonus
end

local function raw_orders()
  local orders = {}
  for _, section in pairs(s.source.sections) do
    if section.type == TRANSITIONAL then
      for _, filter in pairs(section.filters) do
        local item = filter.value
        if item then
          local quality = item.quality
          orders[#orders + 1] = {name = item.name, quality = type(quality) == "string" and quality or quality and quality.name,
            min = filter.min, max = filter.max, active = section.active}
        end
      end
    end
  end
  return orders
end

local function source_snapshot(cell)
  local silo = cell.silo
  local rocket = silo.rocket
  local pod = rocket and rocket.attached_cargo_pod
  local target = silo.transitional_request_target
  local robot_items = {0, 0}
  for _, bot in pairs(cell.port.logistic_network.logistic_robots) do
    local payload = counts(bot.get_inventory(defines.inventory.robot_cargo))
    robot_items[1] = robot_items[1] + payload[1]
    robot_items[2] = robot_items[2] + payload[2]
  end
  return {
    unit = silo.unit_number, automatic = silo.use_transitional_requests,
    target = target and target.index or 0, parts = silo.rocket_parts, status = silo.rocket_silo_status,
    expected = entries(cell.source.filters), silo_in = entries(cell.source.targeted_items_deliver), robots = robot_items,
    pod = pod and pod.unit_number, pod_state = pod and pod.cargo_pod_state,
    cargo = counts(pod and pod.get_inventory(defines.inventory.cargo_unit)),
    staging = counts(silo.get_inventory(defines.inventory.rocket_silo_rocket)),
    attached = counts(silo.get_inventory(defines.inventory.rocket_silo_attached_cargo_unit)),
    source_stock = counts(cell.provider.get_inventory(defines.inventory.chest))
  }
end

local function snapshot()
  local row = source_snapshot(s)
  row.tick, row.phase = game.tick, s.phase
  row.a, row.b = s.A.platform.index, s.B.platform.index
  row.a_in, row.b_in = entries(s.A.point.targeted_items_deliver), entries(s.B.point.targeted_items_deliver)
  row.a_stock, row.b_stock = counts(s.A.main), counts(s.B.main)
  row.orders = raw_orders()
  row.opened = s.player.opened == s.A.hub and "A" or s.player.opened == s.B.hub and "B" or "none"
  if s.other then row.other = source_snapshot(s.other) end
  return row
end

local function shot(name, row)
  row = row or snapshot()
  local stem = OUT .. string.format("%06d-%s", game.tick, name)
  helpers.write_file(stem .. ".json", helpers.table_to_json(row), false)
  s.clock.caption = "Tick " .. game.tick
  game.take_screenshot{player = s.player, path = stem .. ".png", show_gui = true, force_render = true}
  log("INCOMING_SHOT " .. stem)
end

local function hold(name)
  s.waiting = name
  game.speed = 0.15
  helpers.write_file(OUT .. "step-" .. name, tostring(game.tick), false)
  log("INCOMING_WAIT " .. name)
end

local function profile(label)
  local function measure(name, read)
    for sample = 1, 3 do
      local clock = helpers.create_profiler()
      for _ = 1, 3000 do read() end
      clock.stop()
      log{"", "INCOMING_COST ", label, " ", name, " 3000 ", sample, " ", clock}
    end
  end
  measure("empty", function() end)
  measure("hub-deliver", function() return entries(s.A.hub.get_logistic_point(HUB_POINT).targeted_items_deliver) end)
  measure("silo-target", function() return s.silo.transitional_request_target end)
  measure("source-one-pair", function()
    if s.silo.transitional_request_target ~= s.A.platform then return 0 end
    local count = s.silo.get_inventory(defines.inventory.rocket_silo_rocket).get_item_count(s.profile_item)
    for _, item in pairs(s.silo.get_logistic_point(SILO_POINT).targeted_items_deliver) do
      if item.name == ITEM and item.quality == s.profile_item.quality then count = count + item.count end
    end
    return count
  end)
  measure("source-all-pairs", function()
    if s.silo.transitional_request_target ~= s.A.platform then return 0 end
    local cargo = entries(s.silo.get_inventory(defines.inventory.rocket_silo_rocket).get_contents())
    local transit = entries(s.silo.get_logistic_point(SILO_POINT).targeted_items_deliver)
    return cargo[1] + transit[1], cargo[2] + transit[2]
  end)
  measure("target-and-compiled", function()
    if s.silo.transitional_request_target == s.A.platform then return entries(s.silo.get_logistic_point(SILO_POINT).filters) end
  end)
  measure("target-and-sections", function()
    if s.silo.transitional_request_target == s.A.platform then return raw_orders() end
  end)
end

local function setup(player)
  assert(not game.simulation and not game.is_multiplayer())
  s = {player = player, force = player.force, phase = "before", last_target = 0, profile_item = NORMAL}
  s.force.research_all_technologies()
  make_ground(s, 64, "normal")
  if IRON then bots(13, -0.5, 7) else bots(1, -0.5, 6) end
  s.A = station("Probe A", IRON and 50 or 137)
  s.B = station("Probe B", 0)
  open_hub(s.A)
  s.clock = player.gui.screen.add{type = "label", caption = ""}
  s.clock.location = {x = 1090, y = 345}
  s.clock.style.font = "default-bold"
  s.clock.ignored_by_interaction = true
  hold("start")
end

local function start_rocket()
  local input = s.silo.get_inventory(defines.inventory.crafter_input)
  for _, part in ipairs({"processing-unit", "rocket-fuel", "low-density-structure"}) do
    assert(input.insert{name = part, count = 50} == 50)
  end
  s.phase = "A"
  s.start = game.tick
  game.speed = 12
end

function world.advance()
  if not s or not s.waiting then return end
  local stage = s.waiting
  s.waiting = nil
  shot(stage)
  if stage == "start" then
    profile("idle")
    start_rocket()
  elseif stage == "A-rare" then
    s.next_view, s.next_step, s.view_at = s.B, "B-normal", game.tick + 1
  elseif stage == "B-normal" then
    s.next_view, s.next_step, s.view_at = s.A, "A-normal", game.tick + 1
  elseif stage == "A-normal" or stage == "iron-loaded" then
    bots(100, 8, 20)
    game.speed = 8
  elseif stage == "B-rare" then
    request(s.B.section, 2, "rare", 61)
    s.phase = "B"
    game.speed = 8
  elseif stage == "A-renewed" then
    request(s.A.section, 2, "rare", 71)
    s.silo.use_transitional_requests = true
    s.phase = "renewed"
    game.speed = 8
  elseif stage == "after-pod" then
    s.phase = "finished"
  end
end

local function trace(row)
  local tick = row.tick
  row.tick = nil
  local encoded = helpers.table_to_json(row)
  row.tick = tick
  if encoded == s.last_trace then return end
  s.last_trace = encoded
  helpers.write_file(OUT .. "trace.jsonl", helpers.table_to_json(row) .. "\n", true)
end

local function begin_second()
  s.phase = "before-B"
  bots(1, -0.5, 6)
  assert(s.provider.insert{name = ITEM, quality = "rare", count = 2000} == 2000)
  s.silo.rocket_parts = s.silo.prototype.rocket_parts_required
  open_hub(s.B)
  hold("B-rare")
end

local function finish()
  shot("end")
  helpers.write_file(OUT .. "done", tostring(game.tick), false)
  s.phase = "done"
  s.done_tick = game.tick
  game.speed = 1
end

local function second_silo()
  s.profile_item = RARE
  profile("robot-and-staging")
  s.other = {}
  make_ground(s.other, 224, "rare")
  assert(s.port.logistic_network.network_id ~= s.other.port.logistic_network.network_id)
  assert(s.other.port.get_inventory(defines.inventory.roboport_robot).insert{name = "logistic-robot", count = 1} == 1)
  s.other.silo.rocket_parts = s.other.silo.prototype.rocket_parts_required
  request(s.A.section, 2, "rare", 7100)
  s.phase = "two-silos"
  s.second_at = game.tick
end

local function send_extra_pod()
  local pod = assert(s.B.hub.create_cargo_pod())
  assert(pod.get_inventory(defines.inventory.cargo_unit).insert{name = ITEM, quality = "rare", count = 23} == 23)
  pod.cargo_pod_destination = {type = defines.cargo_destination.station, station = s.A.hub}
  s.phase = "both-and-pod"
  s.extra_at = game.tick
  s.extra_pod = pod.unit_number
  shot("pod-assigned")
end

function world.tick()
  if not s then
    local player = game.connected_players[1]
    if player then setup(player) end
    return
  end
  if s.phase == "done" then
    if game.tick == s.done_tick + 30 then log("INCOMING_COMPLETE") end
    return
  end
  if s.view_at and game.tick >= s.view_at then
    open_hub(s.next_view)
    hold(s.next_step)
    s.next_view, s.next_step, s.view_at = nil, nil, nil
  end
  local row = snapshot()
  trace(row)
  s.clock.caption = "Tick " .. game.tick
  if s.start and game.tick - s.start > 36000 then
    shot("timeout", row)
    error("Unreached incoming stage: " .. s.phase)
  end
  if row.target ~= s.last_target then
    shot("target-" .. s.last_target .. "-to-" .. row.target, row)
    s.last_target = row.target
    s.target_changed = game.tick
  elseif s.target_changed and (game.tick == s.target_changed + 1 or game.tick == s.target_changed + 15) then
    shot("target-settled", row)
  end
  if s.waiting then return end
  if s.phase == "A" then
    if not s.building and row.parts > 0 and row.status == defines.rocket_silo_status.building_rocket then
      s.building = true
      shot("building", row)
    end
    if not s.bot and row.robots[1] > 0 then s.bot = true; shot("robot-carrying", row) end
    if IRON and not s.iron_reserved and row.staging[1] == 0 and row.silo_in[1] >= 104 then
      s.iron_reserved = true
      shot("iron-first-reservations", row)
    end
    if IRON and not s.iron_over and row.staging[1] > 50 then
      s.iron_over = true
      shot("iron-over-minimum", row)
    end
    local loaded = row.staging[1]
    if not s.partial and row.target == row.a and loaded >= (IRON and 104 or 1) then
      s.partial = true
      shot("partial-A", row)
      profile("assigned")
      hold(IRON and "iron-loaded" or "A-rare")
    end
    if s.delivered and (game.tick == s.delivered + 1 or game.tick == s.delivered + 2 or game.tick == s.delivered + 15) then
      shot("after-delivery", row)
    end
    if s.delivered and game.tick == s.delivered + 180 then shot("landed-A", row) end
    if s.delivered and game.tick == s.delivered + 200 then
      if IRON then finish() else begin_second() end
    end
  elseif s.phase == "B" and row.target == row.b and math.max(row.staging[2], row.cargo[2], row.attached[2]) > 0 then
    shot("partial-B", row)
    request(s.B.section, 2, "rare", 0)
    s.phase = "removed"
    s.removed = game.tick
    shot("request-removed")
  elseif s.phase == "removed" then
    local age = game.tick - s.removed
    if age == 1 or age == 60 then shot("after-remove", row) end
    if age == 120 then s.silo.use_transitional_requests = false; shot("auto-off") end
    if age == 121 then shot("after-auto-off", row) end
    if age == 180 then open_hub(s.A); hold("A-renewed") end
  elseif s.phase == "renewed" and row.staging[2] > 0 and row.silo_in[2] > 0 then
    shot("loaded-and-robot", row)
    second_silo()
  elseif s.phase == "two-silos" then
    if row.target == row.a and row.other.target == row.a
        and row.other.silo_in[2] + row.other.staging[2] > 0 and row.silo_in[2] + row.staging[2] > 0 then
      shot("two-assigned", row)
      s.phase, s.both_at = "two-active", game.tick
    elseif game.tick > s.second_at + 4000 then
      shot("second-silo-unassigned", row)
      send_extra_pod()
    end
  elseif s.phase == "two-active" and game.tick == s.both_at + 90 then
    shot("two-settled", row)
  elseif s.phase == "two-active" and game.tick == s.both_at + 91 then
    send_extra_pod()
  elseif s.phase == "both-and-pod" then
    if game.tick == s.extra_at + 2 then shot("both-and-pod", row) end
    if game.tick == s.extra_at + 90 then shot("both-and-pod-stable", row) end
    if s.extra_delivered then
      local age = game.tick - s.extra_delivered
      if age == 1 or age == 2 or age == 15 or age == 30 or age == 60 or age == 120 then
        shot("after-extra-delivery", row)
      end
      if age == 180 then hold("after-pod") end
    end
  elseif s.phase == "finished" then
    finish()
  end
end

function world.ordered(event)
  if not s or event.rocket_silo ~= s.silo then return end
  local pod = assert(event.rocket.attached_cargo_pod)
  local row = snapshot()
  row.manifest = counts(pod.get_inventory(defines.inventory.cargo_unit))
  row.launch_pod = pod.unit_number
  s.launch_pod = pod.unit_number
  shot("launch-ordered", row)
end

function world.ascending(event)
  if s and event.launched_by_rocket and event.cargo_pod.unit_number == s.launch_pod then shot("departed") end
end

function world.delivered(event)
  if s and event.cargo_pod.unit_number == s.extra_pod then s.extra_delivered = game.tick end
  if s and event.cargo_pod.unit_number == s.launch_pod then
    shot("delivered")
    if s.phase == "A" then s.delivered = game.tick end
  end
end

return world
