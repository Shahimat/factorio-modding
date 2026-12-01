-- A test player in simulation never gets the startup button through the
-- normal lifecycle. Preparation calls the real renderer in the mod's
-- sandbox, not input handlers.
local open_button = require('src.gui.btn-modal-open.button')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local dispatcher = require('prototypes.dispatcher')
local legacy_cleanup = require('prototypes.legacy_cleanup')
local tick = require('src.gui.tick')
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local adapter = {}

-- Hover log (dev-only): the names of the elements the cursor hovered with
-- the tick — the stand checks that an overlay of an inactive slot raises
-- hover events. The hover handler of the mod reads drag.hover at the call.
local hovers = {}
local production_hover = drag.hover
drag.hover = function(player_index, element)
  if element and element.valid and #hovers < 500 then
    hovers[#hovers + 1] = { name = element.name, tick = game.tick }
  end
  return production_hover(player_index, element)
end

-- Perf probe (dev-only): the mod's own handlers are re-subscribed through
-- profilers — the game keeps one handler per event per mod, so the wrapped
-- subscription replaces the production one for the measuring session only.
-- Lua cannot read the profiler numbers, so every sample is one log line.
local perf_window = 'idle'
local perf_running = false

local function metered(kind, run)
  return function(event)
    local profiler = helpers.create_profiler(true)
    profiler.restart()
    run(event)
    profiler.stop()
    log({ '', 'OL_PERF ' .. kind .. ' ' .. perf_window .. ' total=', profiler })
  end
end

-- The stand subscribes each handler once; after the probe the same handlers
-- delegate to the production functions without a profiler.
local function perf_tick(event)
  if perf_running then
    metered('tick', tick.run)(event)
  else
    tick.run(event)
  end
end

local function perf_slice(event)
  if perf_running then
    metered('slice', controller.slice)(event)
  else
    controller.slice(event)
  end
end

--- A meter of one step of the slice or of the dispatcher pass: the step
--- calls the returned function when it is done.
local function part_meter(kind)
  local profiler = helpers.create_profiler(true)
  profiler.restart()
  return function()
    profiler.stop()
    log({ '', 'OL_PERF ' .. kind .. ' ' .. perf_window .. ' total=', profiler })
  end
end

local function platform_traces()
  local traces = {}
  for _, force in pairs(game.forces) do
    for index, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid then
        local groups = {}
        local sections = platform.hub.get_logistic_sections()
        for position = 1, sections.sections_count do
          local section = sections.get_section(position)
          groups[#groups + 1] = section.group
        end
        traces[tostring(index)] = { unit = platform.hub.unit_number, groups = groups }
      end
    end
  end
  return traces
end

function adapter.register()
  remote.add_interface('shm-orbital-ui-tests', {
    prepare_player = function(player_index)
      local player = assert(game.get_player(player_index))
      return open_button.ensure(player).get_mod()
    end,
    -- Dev-only probes for e2e scenarios: the v2 filter registry and the
    -- group names of every platform as JSON.
    debug_v2 = function()
      local function from_names(set)
        local names = {}
        for name in pairs(set or {}) do names[#names + 1] = name end
        table.sort(names)
        return table.concat(names, ",")
      end
      local out = { v2 = {}, platforms = platform_traces() }
      for index, entry in pairs(storage.v2 or {}) do
        local filters = {}
        for id, filter in pairs(entry.filters) do
          filters[#filters + 1] = { id = id, name = filter.name, kind = filter.kind,
            from = from_names(filter.from), source = filter.source, sink = filter.sink, supply = filter.supply, proxy = filter.proxy,
            items = filter.items, blocks = filter.blocks }
        end
        out.v2[tostring(index)] = { next_id = entry.next_id, filters = filters }
      end
      return helpers.table_to_json(out)
    end,
    -- Dev-only: a filter patch through the same production path as the row
    -- (registry first, then the model rebuild in the same tick). The native
    -- run cannot type text or pick a slot item, so a rename or a kind change
    -- is sent here, never into the handlers.
    debug_assignment = function(player_index, platform_index, patch)
      apply.assignment_patch(assert(game.get_player(player_index)), platform_index, patch.id, patch)
    end,
    -- Dev-only: a new assignment through the production path of the add
    -- button; returns its id. The world acceptance has no modal to click.
    debug_assignment_add = function(player_index, platform_index)
      local player = assert(game.get_player(player_index))
      local entry = storage.v2 and storage.v2[platform_index]
      local before = entry and entry.next_id or 1
      apply.assignment_add(player, platform_index)
      entry = assert(storage.v2[platform_index])
      local id = 0
      for key in pairs(entry.filters) do
        if key > id then id = key end
      end
      assert(id == before or entry.filters[id] ~= nil, 'New assignment was not registered')
      return id
    end,
    -- Dev-only: removing an assignment through the production path of the
    -- delete button — the world acceptance has no modal to click.
    debug_assignment_remove = function(player_index, platform_index, id)
      apply.assignment_remove(assert(game.get_player(player_index)), platform_index, id)
    end,
    -- Dev-only: a slot drag and a group link through the production path —
    -- the native driver has no mouse-down/mouse-up and no drop-down choice.
    debug_board_move = function(player_index, platform_index, id, block, from, to)
      apply.board_move(assert(game.get_player(player_index)), platform_index, id, block, from, to)
    end,
    -- Dev-only: the focus lookup of the mod — the element by name inside
    -- the modal or its popup window, the way apply.on_tick searches it.
    debug_find = function(player_index, name)
      local element = apply.find_element and apply.find_element(assert(game.get_player(player_index)), name) or nil
      return element and element.valid and element.type or nil
    end,
    -- Dev-only: names of the hovered elements since a tick, the latest last.
    debug_hovers = function(since_tick)
      local names = {}
      for _, entry in ipairs(hovers) do
        if entry.tick >= since_tick then names[#names + 1] = entry.name .. '@' .. entry.tick end
      end
      return names
    end,
    -- Dev-only: a pick in an empty board slot through the production path of
    -- the board — the native driver cannot pick in the game's item chooser.
    -- `quality` is optional (nil — the normal quality).
    debug_board_pick = function(player_index, platform_index, id, block, name, pos, x, y, quality)
      apply.board_pick(assert(game.get_player(player_index)), platform_index, id, block, name, quality, pos, { x = x, y = y })
    end,
    -- Dev-only: the quality button of the amount window through its
    -- production path — the native driver cannot choose in the game's list.
    debug_board_quality = function(player_index, platform_index, id, block, pos, quality)
      return apply.board_quality(assert(game.get_player(player_index)), platform_index, id, block, pos, quality)
    end,
    -- Dev-only: close the amount window as a click outside it does.
    debug_close_amount = function(player_index)
      apply.close_amount(player_index)
    end,
    -- Dev-only: the planet pipette of the stand. The test player of a
    -- Factoriopedia simulation holds no item in the cursor — the game drops
    -- it in the same tick — so the hand is emulated: `debug_pipette` puts a
    -- planet into the emulated hand (nil releases it), `debug_pipette_planet`
    -- reads what the pickers will see as the hand.
    debug_pipette = function(player_index, planet)
      pipette.force(player_index, planet)
    end,
    debug_pipette_planet = function(player_index)
      return pipette.planet(assert(game.get_player(player_index))) or ''
    end,
    -- Dev-only: the board items of a block through the production path of a
    -- pick or a right click — the one-item rule rejects a foreign item here.
    debug_board_set = function(player_index, platform_index, id, block, items)
      apply.board_set(assert(game.get_player(player_index)), platform_index, id, block, items)
    end,
    -- Dev-only: the refused additions of every force as JSON.
    debug_notices = function()
      return helpers.table_to_json(storage.v2_notices or {})
    end,
    -- Dev-only: the migration of a save as on_configuration_changed runs
    -- it — the stand checks the one-time cleanup of the retired schemes.
    debug_migrate = function()
      controller.migrate()
    end,
    -- Dev-only: storages of the retired schemes as a save of 1.0.0 keeps
    -- them — the resolver turned off the group `held` of the platform and
    -- kept a directed depot on the hub.
    debug_legacy_seed = function(platform_index, hub_unit_number, held)
      storage.platforms = { [platform_index] = { released = { [held] = true }, owned_off = { [held] = { true } } } }
      storage.depot_hubs = { [hub_unit_number] = { entries = {}, guards = {} } }
      storage.orbit = {}
    end,
    -- Dev-only: whether storages of the retired schemes are still present.
    debug_legacy_pending = function()
      return legacy_cleanup.pending()
    end,
    -- Dev-only probes of the real hand of the test player: put one piece of
    -- an item into the hand and read the hand back ('' when empty). Under the
    -- character controller the simulation player keeps a script-made item,
    -- so the pipette is checked on the real hand (the orbital profile).
    debug_cursor_set = function(player_index, name)
      local player = assert(game.get_player(player_index))
      return player.cursor_stack.set_stack({ name = name, count = 1 })
    end,
    debug_cursor_read = function(player_index)
      local player = assert(game.get_player(player_index))
      local stack = player.cursor_stack
      return stack.valid_for_read and (stack.name .. 'x' .. stack.count) or ''
    end,
    -- Dev-only: the typed group name through the production confirm path of
    -- the change-group window — the native driver cannot type.
    debug_group = function(player_index, platform_index, id, block, name, whole)
      local player = assert(game.get_player(player_index))
      apply.group_set(player, platform_index, id, block, name, whole == true)
      apply.close_amount(player_index)
    end,
    -- Factorio permits this write only inside the mod owning the setting.
    -- The engine delivers the real setting-change event; no handler is called.
    set_enabled = function(value)
      assert(type(value) == 'boolean', 'Expected a boolean setting value')
      settings.global[controller.SETTING] = { value = value }
    end,
    -- Dev-only perf probe: name the measuring window, start and stop the
    -- profilers around the production per-tick and per-slice handlers.
    perf_window = function(name)
      perf_window = name
    end,
    perf_start = function()
      -- The game keeps one handler per event per mod: these subscriptions
      -- replace the production ones for the measuring session. The steps
      -- of a slice and of a dispatcher pass are metered as their own kinds.
      perf_running = true
      controller.meter = part_meter
      dispatcher.meter = part_meter
      script.on_event(defines.events.on_tick, perf_tick)
      script.on_nth_tick(controller.SLICE_TICKS, perf_slice)
    end,
    perf_stop = function()
      perf_running = false
      controller.meter = nil
      dispatcher.meter = nil
    end,
  })
end

return adapter
