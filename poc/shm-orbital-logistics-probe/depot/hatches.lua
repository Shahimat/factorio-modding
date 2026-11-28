-- Hatch cadence of one hub: how fast a hub launches and receives cargo pods.
-- Companion of pods.lua on the same process/protocol driver: eight starter
-- platforms on Nauvis, every pod carries ten stacks. Timings come from engine
-- events, not from profilers: ticks from the destination write to the start and
-- end of the ascent, the end of the descent and the delivery of every pod.
local fixture = require("probe-fixture")

local PLATFORMS = 8
local ITEM = "iron-plate"
local POD_STACKS, STACK_SIZE = 10, 100
local CADENCE_FROM, CADENCE_TO = 10, 609
local SECOND_FROM, SECOND_TO = 620, 1129
local DENSE_FIRST, DENSE_STEP, DENSE_ROUNDS = 700, 130, 4
local RESULT_TICK = 4000
local HATCH_CYCLE = 120
local LANDING_WINDOW = 550
local HUBS = {launcher = 1, burst_a = 3, burst_b = 5, steady = 7, cadence_sink = 2, burst_sink = 4, steady_sink = 6, dense_sink = 8}
local EVENT_KINDS = {
  on_cargo_pod_started_ascending = "asc", on_cargo_pod_finished_ascending = "fin_asc",
  on_cargo_pod_finished_descending = "fin_desc", on_cargo_pod_delivered_cargo = "delivered"
}

-- facts are logged at RESULT_TICK; the result is read one age later, after that update.
local scenario = {
  name = "orbital-depot-hatches", actions = {},
  capture = {before = 20, after = RESULT_TICK + 51}, result_at = RESULT_TICK + 1
}
local hubs = {}
local facts = {flights = {}}
local cadence, steady, launches = {}, {}, {}

local function hub(index)
  return hubs[index]
end

local function load(pod)
  local cargo = pod.get_inventory(defines.inventory.cargo_unit)
  for slot = 1, POD_STACKS do cargo[slot].set_stack{name = ITEM, count = STACK_SIZE} end
end

local function launch(source, destination, group)
  local pod = source.create_cargo_pod()
  if not pod then return false end
  load(pod)
  pod.cargo_pod_destination = {
    type = defines.cargo_destination.station, station = destination, transform_launch_products = false
  }
  facts.flights[pod.unit_number] = {group = group, created = game.tick}
  launches[#launches + 1] = pod.unit_number
  return true
end

local function busy_outputs(entity)
  local count = 0
  for _, hatch in pairs(entity.cargo_hatches) do
    if hatch.is_output_compatible and hatch.busy then count = count + 1 end
  end
  return tostring(count)
end

local function note(event, kind)
  local pod = event.cargo_pod
  if not (pod and pod.valid) then return end
  local flight = facts.flights[pod.unit_number]
  if flight then flight[kind] = event.tick end
end

function scenario.setup(player)
  player.gui.screen.add{type = "label", caption = "Hatch cadence probe — engine events only", ignored_by_interaction = true}.location = {16, 16}
  local force = player.force
  for index = 1, PLATFORMS do
    hubs[index] = fixture.platform(force, "hatches " .. index)
    hubs[index].providing_to_other_platforms = index % 2 == 1
  end
  for name, kind in pairs(EVENT_KINDS) do
    script.on_event(defines.events[name], function(event) note(event, kind) end)
  end
  local input, output = 0, 0
  for _, hatch in pairs(hub(HUBS.launcher).cargo_hatches) do
    if hatch.is_input_compatible then input = input + 1 end
    if hatch.is_output_compatible then output = output + 1 end
  end
  facts.hatches = {input = input, output = output}
  facts.hub_slots = #hub(HUBS.launcher).get_inventory(defines.inventory.hub_main)
end

function scenario.update(age)
  local tick = age - 1
  -- One create attempt per tick: the S/n pattern is the launch cadence of a hub.
  if tick >= CADENCE_FROM and tick <= CADENCE_TO then
    cadence[#cadence + 1] = launch(hub(HUBS.launcher), hub(HUBS.cadence_sink), "cadence") and "S" or "n"
    facts.launcher_busy = (facts.launcher_busy or "") .. busy_outputs(hub(HUBS.launcher))
  end
  if tick == SECOND_FROM then
    for _, index in ipairs({HUBS.burst_a, HUBS.burst_b}) do
      for _ = 1, 3 do launch(hub(index), hub(HUBS.burst_sink), "burst") end
    end
  end
  if tick >= SECOND_FROM and tick <= SECOND_TO then
    steady[#steady + 1] = launch(hub(HUBS.steady), hub(HUBS.steady_sink), "steady") and "S" or "n"
  end
  -- Six pods every DENSE_STEP ticks to one recipient: the pressure of a burst round.
  if tick >= DENSE_FIRST and tick < DENSE_FIRST + DENSE_ROUNDS * DENSE_STEP and (tick - DENSE_FIRST) % DENSE_STEP == 0 then
    for _, index in ipairs({HUBS.burst_a, HUBS.burst_b}) do
      for _ = 1, 3 do launch(hub(index), hub(HUBS.dense_sink), "dense") end
    end
  end
  if tick == RESULT_TICK then
    facts.cadence = table.concat(cadence)
    facts.steady = table.concat(steady)
    facts.launched = #launches
    for _, flight in pairs(facts.flights) do
      -- Ticks from the destination write to each engine event.
      for _, kind in pairs(EVENT_KINDS) do
        if flight[kind] then flight[kind] = flight[kind] - flight.created end
      end
    end
    log("PODS_FACTS " .. helpers.table_to_json(facts))
  end
end

function scenario.checks()
  -- Launch cadence: three pods, then 117 busy ticks, repeated for the whole window.
  local waves = {}
  for _, flight in pairs(facts.flights) do
    if flight.group == "cadence" and flight.fin_desc then waves[#waves + 1] = flight.created + flight.fin_desc end
  end
  table.sort(waves)
  local every_550 = #waves >= 9
  for index = 4, #waves do
    if waves[index] - waves[index - 3] ~= LANDING_WINDOW then every_550 = false end
  end
  return {
    {name = "cadence attempts", expected = CADENCE_TO - CADENCE_FROM + 1, actual = #cadence},
    {name = "steady attempts", expected = SECOND_TO - SECOND_FROM + 1, actual = #steady},
    {name = "pods launched", expected = 15 + 15 + 6 + 18, actual = #launches},
    {name = "launch cadence is three pods then 117 busy ticks",
      expected = string.rep("SSS" .. string.rep("n", HATCH_CYCLE - 3), 5), actual = facts.cadence},
    {name = "cadence sink lands waves of three every 550 ticks", expected = true, actual = every_550}
  }
end

return scenario
