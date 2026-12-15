local ADAPTER = 'shm-orbital-ui-tests'
local ITEM = 'iron-plate'
local options = require('run-options')
local create_planet_stock = options.seed and require('planet_stock')

local first

local function observe(event)
  if not first then
    first = event.tick
    log('OL_STARTUP first tick=' .. first)
  end
  if storage.saved and (event.tick == first or event.tick == first + options.ticks - 1) then
    assert(storage.silo.transitional_request_target == storage.receiver
      and not storage.receiver.can_leave_current_location(), 'Automatic order no longer targets the receiver')
    log('OL_STARTUP active order tick=' .. event.tick)
  end
end

local function measure_card()
  local player = game.connected_players[1]
  if first or not player then return end
  first = game.tick
  local receiver = storage.receiver
  assert(storage.saved and storage.silo.transitional_request_target == receiver, 'Expected the startup fixture with a loading silo')
  local function refresh(label, expected_reads)
    local before = remote.call(ADAPTER, 'debug_overview_counts', player.index).reads
    for _ = 1, 3 do
      local clock = helpers.create_profiler()
      remote.call(ADAPTER, 'debug_refresh_overview', player.force.name)
      clock.stop()
      log{'', 'OL_STARTUP card ', label, ' ', clock}
    end
    assert(remote.call(ADAPTER, 'debug_overview_counts', player.index).reads - before == expected_reads,
      'Unexpected number of hub snapshots with the card ' .. label)
  end
  refresh('closed', 0)
  assert(remote.interfaces[ADAPTER].debug_stock_widgets, 'The card probe requires the rocket-loading test adapter')
  remote.call(ADAPTER, 'debug_modal_open', player.index)
  local slot = remote.call(ADAPTER, 'debug_stock_widgets', player.index, receiver.index, 1)
  assert(slot and slot.valid and slot.name == 'shm_ol_v2_quota_' .. receiver.index .. '_1_1__slot_1')
  refresh('open', 3)
  log('OL_STARTUP card complete')
end

local function platform(player, name, kind)
  local p = assert(player.force.create_space_platform{
    name = name, planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
  })
  p.apply_starter_pack()
  p.hub.request_missing_construction_materials = false
  p.hub.get_inventory(defines.inventory.hub_main).clear()
  local id = remote.call(ADAPTER, 'debug_assignment_add', player.index, p.index)
  remote.call(ADAPTER, 'debug_assignment', player.index, p.index, {
    id = id, kind = kind, source = 'platforms', from = kind == 'transport' and {fulgora = true} or {},
    to = {nauvis = true}, blocks = {{active = true, items = {{name = ITEM, min = 5000}}}},
  })
  return p
end

local function build(event)
  local player = assert(game.get_player(event.player_index))
  player.force.research_all_technologies()
  local receiver = platform(player, 'Receiver', 'reserve')
  platform(player, 'Empty supplier', 'transport')
  local section = assert(receiver.hub.get_logistic_sections().add_section())
  section.set_slot(1, { value = {type = 'item', name = ITEM, quality = 'normal', comparator = '='},
    min = 1000, request_from = 'planet', import_from = 'nauvis' })
  local stock, silo, port = create_planet_stock(player.force)
  assert(stock.insert{name = ITEM, count = 1000} == 1000)
  port.get_inventory(defines.inventory.roboport_robot).insert{name = 'logistic-robot', count = 1}
  player.force.worker_robots_storage_bonus = 6
  player.force.worker_robots_speed_modifier = -0.5
  silo.rocket_parts = silo.prototype.rocket_parts_required
  local surface = silo.surface
  for x = 20, 147 do
    for y = 20, 83 do
      surface.set_chunk_generated_status({x, y}, defines.chunk_generated_status.entities)
      for i = 0, 7 do
        for j = 0, 7 do
          assert(surface.create_entity{name = 'steel-chest', force = player.force, position = {32 * x + i, 32 * y + j}})
        end
      end
    end
  end
  storage.silo, storage.receiver, storage.stock = silo, receiver, stock
  game.speed = 8
end

local function save(event)
  if storage.saved then return end
  local silo = storage.silo
  if not silo or event.tick % 10 ~= 0 then return end
  local staged = silo.get_inventory(defines.inventory.rocket_silo_rocket).get_item_count(ITEM)
  assert(event.tick < 6000, 'No partial load for the receiver: status=' .. silo.rocket_silo_status
    .. ', staged=' .. staged .. ', remaining=' .. storage.stock.get_item_count(ITEM))
  if silo.transitional_request_target ~= storage.receiver or staged == 0 then return end
  assert(not storage.receiver.can_leave_current_location())
  storage.stock.clear()
  storage.saved = true
  game.speed = 1
  log('OL_STARTUP seed ready at ' .. event.tick)
  game.auto_save('orbital-startup')
end

local on_tick = observe
if options.seed then
  script.on_event(defines.events.on_player_created, build)
  on_tick = save
elseif options.card then
  on_tick = measure_card
end
script.on_event(defines.events.on_tick, on_tick)
