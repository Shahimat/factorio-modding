local open_button = require('src.gui.btn-modal-open.button')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local dispatcher = require('prototypes.dispatcher')
local legacy_cleanup = require('prototypes.legacy_cleanup')
local assignments = require('prototypes.filters')
local snapshot = require('prototypes.snapshot')
local model = require('src.gui.model')
local tick = require('src.gui.tick')
local gui_engine = require('src.gui.engine')
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local save_fixture = require('tests.ui.save-fixture')
local adapter = {}

local hub_reads = 0
local read_hub = snapshot.of_hub
snapshot.of_hub = function(hub)
  hub_reads = hub_reads + 1
  return read_hub(hub)
end

local hovers = {}
local production_hover = drag.hover
drag.hover = function(player_index, element)
  if element and element.valid and #hovers < 500 then
    hovers[#hovers + 1] = { name = element.name, tick = game.tick }
  end
  return production_hover(player_index, element)
end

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
    persistence_setup = save_fixture.setup,
    persistence_check = save_fixture.check,
    prepare_player = function(player_index)
      local player = assert(game.get_player(player_index))
      return open_button.ensure(player).get_mod()
    end,
    debug_v2 = function()
      local function from_names(set)
        local names = {}
        for name in pairs(set or {}) do names[#names + 1] = name end
        table.sort(names)
        return table.concat(names, ",")
      end
      local out = { v2 = {}, platforms = platform_traces() }
      for _, force in pairs(game.forces) do
        for index, platform in pairs(force.platforms) do
          local filters = {}
          for _, filter in ipairs(assignments.list(platform)) do
            filters[#filters + 1] = { id = filter.id, name = filter.name, kind = filter.kind,
              from = from_names(filter.from), source = filter.source, sink = filter.sink, supply = filter.supply, proxy = filter.proxy,
              items = filter.items, blocks = filter.blocks }
          end
          local next_id = assignments.next_id(platform)
          if #filters > 0 or next_id > 1 then
            out.v2[tostring(index)] = { next_id = next_id, filters = filters }
          end
        end
      end
      return helpers.table_to_json(out)
    end,
    debug_assignment = function(player_index, platform_index, patch)
      apply.assignment_patch(assert(game.get_player(player_index)), platform_index, patch.id, patch)
    end,
    debug_assignment_add = function(player_index, platform_index)
      local player = assert(game.get_player(player_index))
      return assert(apply.assignment_add(player, platform_index), 'New assignment was not registered')
    end,
    debug_assignment_remove = function(player_index, platform_index, id)
      apply.assignment_remove(assert(game.get_player(player_index)), platform_index, id)
    end,
    debug_board_move = function(player_index, platform_index, id, block, from, to)
      apply.board_move(assert(game.get_player(player_index)), platform_index, id, block, from, to)
    end,
    debug_find = function(player_index, name)
      local element = apply.find_element and apply.find_element(assert(game.get_player(player_index)), name) or nil
      return element and element.valid and element.type or nil
    end,
    debug_hovers = function(since_tick)
      local names = {}
      for _, entry in ipairs(hovers) do
        if entry.tick >= since_tick then names[#names + 1] = entry.name .. '@' .. entry.tick end
      end
      return names
    end,
    debug_board_pick = function(player_index, platform_index, id, block, name, pos, x, y, quality)
      apply.board_pick(assert(game.get_player(player_index)), platform_index, id, block, name, quality, pos, { x = x, y = y })
    end,
    debug_board_quality = function(player_index, platform_index, id, block, pos, quality)
      return apply.board_quality(assert(game.get_player(player_index)), platform_index, id, block, pos, quality)
    end,
    debug_close_amount = function(player_index)
      apply.close_amount(player_index)
    end,
    debug_pipette = function(player_index, planet)
      pipette.force(player_index, planet)
    end,
    debug_pipette_planet = function(player_index)
      return pipette.planet(assert(game.get_player(player_index))) or ''
    end,
    debug_board_set = function(player_index, platform_index, id, block, items)
      apply.board_set(assert(game.get_player(player_index)), platform_index, id, block, items)
    end,
    debug_notices = function()
      local notices = {}
      for _, force in pairs(game.forces) do
        for index, platform in pairs(force.platforms) do
          for _, filter in ipairs(assignments.list(platform)) do
            local notice = assignments.notice(platform, filter.id)
            if notice then
              notices[force.name] = notices[force.name] or {}
              local targets = notices[force.name]
              targets[index] = targets[index] or {}
              targets[index][filter.id] = notice
            end
          end
        end
      end
      return helpers.table_to_json(notices)
    end,
    debug_refresh_overview = function(force_name)
      model.refresh_watched(force_name)
    end,
    debug_overview_counts = function(player_index)
      local renders = 0
      for _, record in pairs(storage.gui_engine.instances) do
        if record.player_index == player_index then renders = renders + record.renders end
      end
      return { reads = hub_reads, renders = renders }
    end,
    debug_migrate = function()
      controller.migrate()
    end,
    debug_legacy_seed = function(platform_index, hub_unit_number, held)
      storage.platforms = { [platform_index] = { released = { [held] = true }, owned_off = { [held] = { true } } } }
      storage.depot_hubs = { [hub_unit_number] = { entries = {}, guards = {} } }
      storage.orbit = {}
    end,
    debug_legacy_pending = function()
      return legacy_cleanup.pending()
    end,
    debug_cursor_set = function(player_index, name)
      local player = assert(game.get_player(player_index))
      return player.cursor_stack.set_stack({ name = name, count = 1 })
    end,
    debug_cursor_read = function(player_index)
      local player = assert(game.get_player(player_index))
      local stack = player.cursor_stack
      return stack.valid_for_read and (stack.name .. 'x' .. stack.count) or ''
    end,
    debug_cursor_hand = function(player_index)
      local player = assert(game.get_player(player_index))
      local stack, ghost = player.cursor_stack, player.cursor_ghost
      if stack.valid_for_read and not pipette.is_proxy(stack.name) then
        return 'stack:' .. stack.name .. '|' .. (stack.quality and stack.quality.name or '<nil>') .. '|' .. stack.count
      end
      if not ghost then
        return ''
      end
      local name, quality = ghost.name, ghost.quality
      return 'ghost:' .. (type(name) == 'string' and name or name and name.name or '<nil>') .. '|'
        .. (type(quality) == 'string' and quality or quality and quality.name or '<nil>')
    end,
    debug_inventory_quality = function(player_index, name)
      local player = assert(game.get_player(player_index))
      local inventory = player.character and player.character.get_main_inventory()
      if not inventory then return '<no inventory>' end
      local parts = {}
      for quality, count in pairs(inventory.get_item_quality_counts(name)) do
        parts[#parts + 1] = tostring(quality) .. '=' .. tostring(count)
      end
      table.sort(parts)
      return table.concat(parts, ',')
    end,
    debug_modal_open = function(player_index)
      local player = assert(game.get_player(player_index))
      if not gui_engine.modal_open(player_index) then
        gui_engine.toggle_modal(player)
      end
    end,
    debug_group = function(player_index, platform_index, id, block, name, whole)
      local player = assert(game.get_player(player_index))
      apply.group_set(player, platform_index, id, block, name, whole == true)
      apply.close_amount(player_index)
    end,
    set_enabled = function(value)
      assert(type(value) == 'boolean', 'Expected a boolean setting value')
      settings.global[controller.SETTING] = { value = value }
    end,
    perf_window = function(name)
      perf_window = name
    end,
    perf_start = function()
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
