local open_button = require('src.gui.btn-modal-open.button')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local dispatcher = require('prototypes.dispatcher')
local pods = require('prototypes.pods')
local planet_supply = require('prototypes.planet_supply')
local legacy_cleanup = require('prototypes.legacy_cleanup')
local assignments = require('prototypes.filters')
local group_holders = require('prototypes.group_holders')
local snapshot = require('prototypes.snapshot')
local model = require('src.gui.model')
local detail_model = require('src.gui.modal.shared.detail_model')
local tick = require('src.gui.tick')
local gui_engine = require('src.gui.engine')
local drag = require('src.gui.modal.shared.drag')
local reorder = require('src.gui.modal.shared.reorder')
local reorder_view = require('src.gui.modal.shared.reorder_view')
local reorder_snapshot = require('src.gui.modal.shared.reorder_snapshot')
local pipette = require('src.gui.modal.shared.pipette')
local save_fixture = require('tests.ui.save-fixture')
local legacy_seed = require('tests.ui.legacy-seed')
local hover = require('src.gui.modal.shared.hover')
local marker = require('prototypes.marker')
local board = require('prototypes.board')
local section_cleanup = require('prototypes.section_cleanup')
local adapter = {}
local read_loading, scan_ticks = planet_supply.add_loading, nil

local REGISTRY_FIELDS = { 'id', 'name', 'kind', 'source', 'sink', 'supply', 'proxy', 'broken', 'collectors' }
local NAME_PREFIX = 'shm_ol_assignment_name_'
local slot_writes = { hub = nil, counts = {} }
local hovered = { tick = nil }
local cleanup = { runs = {}, fault = nil }
local reorder_handlers
local reorder_calls
local move_handlers
local move_calls

local function preview_profile(negative, scale, parked)
  local view, snapshot = reorder_view, reorder_snapshot
  local show, restore = snapshot.show, view.restore
  local function descendants(node)
    local n = 0
    for _, child in ipairs(node.children) do n = n + 1 + descendants(child) end
    return n
  end
  snapshot.show = function(instances, scene, ...)
    local elapsed = helpers.create_profiler()
    local shown = show(instances, scene, ...)
    elapsed.stop()
    if shown then
      log({'', 'REORDER_ACCEPT_COST snapshot scale=' .. scale .. ' collapsed=' .. parked .. ' nodes=' .. descendants(scene.preview) .. ' total=', elapsed})
      snapshot.show = show
    end
    return shown
  end
  view.restore = function(scene, ...)
    if not scene or scene.restored or not scene.preview.valid or not scene.preview.visible then return restore(scene, ...) end
    local elapsed = helpers.create_profiler()
    restore(scene, ...)
    elapsed.stop()
    log({'', 'REORDER_ACCEPT_COST cleanup scale=' .. scale .. ' collapsed=' .. parked .. ' total=', elapsed})
    view.restore = restore
  end
  if negative then
    local move = view.move
    view.move = function(scene, location)
      local target = move(scene, location)
      if scene.source.reorder_kind == 'assignment' and scene.placeholder and scene.gap_index ~= scene.source_index then
        scene.floating.parent.swap_children(scene.placeholder.get_index_in_parent(), scene.first_slot + scene.source_index - 1)
        scene.gap_index = scene.source_index
      end
      return target
    end
  end
end

local function reorder_probe(player_index, mode)
  if mode == 'start' then
    assert(not reorder_handlers, 'Reorder probe is already running')
    reorder_handlers, reorder_calls = {}, 0
    move_handlers, move_calls = {}, {assignment = 0, block = 0}
    for _, kind in ipairs({'assignment', 'block'}) do
      local name = kind .. '_move'
      local operation = assert(apply[name])
      move_handlers[name] = operation
      apply[name] = function(...)
        move_calls[kind] = move_calls[kind] + 1
        return operation(...)
      end
    end
    for name, handler in pairs(reorder) do
      if type(handler) == 'function' then
        reorder_handlers[name] = handler
        reorder[name] = function(...)
          reorder_calls = reorder_calls + 1
          return handler(...)
        end
      end
    end
  end
  assert(reorder_handlers, 'Reorder probe is not running')
  local gesture = storage.row_drags and storage.row_drags[player_index]
  local source = gesture and gesture.source
  local result = { calls = reorder_calls, armed = gesture ~= nil, assignment_moves = move_calls.assignment, block_moves = move_calls.block,
    source_kind = source and source.reorder_kind or '', source_index = source and (source.block or source.assignment) or 0 }
  if mode == 'stop' then
    for name, handler in pairs(reorder_handlers) do reorder[name] = handler end
    for name, handler in pairs(move_handlers) do apply[name] = handler end
    reorder_handlers = nil
  end
  return result
end

local production_enter = hover.enter
hover.enter = function(player_index, element)
  if element and element.valid and type(element.name) == 'string' and string.sub(element.name, 1, #NAME_PREFIX) == NAME_PREFIX then
    hovered.tick = game.tick
  end
  return production_enter(player_index, element)
end

local function written_kind(section, index)
  local slot = section.get_slot(index)
  return slot and slot.value and 'set' or 'clear'
end

local applies = {}
local production_apply = assignments.apply
local function counting_apply(platform)
  applies[platform.index] = (applies[platform.index] or 0) + 1
  return production_apply(platform)
end
assignments.apply = counting_apply

local production_slots = assignments.on_slot_changed
assignments.on_slot_changed = function(event)
  local section = event.section
  local owner = section and section.valid and section.owner
  if owner and owner.valid then
    local unit = owner.unit_number
    local counts = slot_writes.counts[unit] or { set = 0, clear = 0 }
    local kind = written_kind(section, event.slot_index)
    counts[kind] = counts[kind] + 1
    slot_writes.counts[unit] = counts
  end
  return production_slots(event)
end

local production_reclaim = assignments.reclaim
assignments.reclaim = function(hub, ...)
  if cleanup.fault == hub.unit_number then
    error('injected cleanup failure', 0)
  end
  return production_reclaim(hub, ...)
end

local production_recover = assignments.recover_groups
local recovering = true
local function switched_recover(platform, cache)
  if not recovering then
    return false
  end
  return production_recover(platform, cache)
end
assignments.recover_groups = switched_recover

local production_run = section_cleanup.run
section_cleanup.run = function(origin)
  local count = production_run(origin)
  cleanup.runs[#cleanup.runs + 1] = count
  return count
end

local function take_writes(unit_number)
  local counts = slot_writes.counts[unit_number] or { set = 0, clear = 0 }
  slot_writes.counts[unit_number] = nil
  return { set = counts.set, clear = counts.clear }
end

local function own_mark(section, platform_index)
  local mark = marker.read(section)
  if not mark or not section.is_manual or mark.platform_index ~= platform_index then
    return nil
  end
  local place = mark.base == 'req' and marker.place(section) or nil
  return tostring(mark.id) .. ' ' .. mark.kind .. ' ' .. mark.base .. (place and ' ' .. place or '')
end

local function role_mark(section, platform_index, id, role)
  local base, place = assignments.role_parts(role)
  local mark = marker.read(section)
  if not mark or not section.is_manual or mark.platform_index ~= platform_index or mark.id ~= id or mark.base ~= base
    or (base ~= assignments.HOLD and marker.place(section) ~= place) then
    return nil
  end
  return tostring(id) .. ' ' .. mark.kind .. ' ' .. base .. (place and ' ' .. place or '')
end

local function stable(value)
  local kind = type(value)
  if kind ~= 'table' then
    return kind == 'string' and '"' .. value .. '"' or tostring(value)
  end
  local keys, parts = {}, {}
  for key in pairs(value) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) < type(b)
  end)
  for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. '=' .. stable(value[key]) end
  return '{' .. table.concat(parts, ',') .. '}'
end

local function registry_text(platform_index)
  local entry = storage.v2 and storage.v2[platform_index]
  if not entry then return 'none' end
  local out = { next_id = entry.next_id, applied_location = entry.applied_location, location = entry.location,
    filters = {}, sections = {} }
  local order, tokens = {}, 0
  for _, filter in ipairs(assignments.list({ index = platform_index })) do
    local copy = {}
    for _, field in ipairs(REGISTRY_FIELDS) do copy[field] = filter[field] end
    copy.from, copy.to, copy.items, copy.duplicates = filter.from, filter.to, filter.items, filter.duplicates
    copy.blocks = {}
    for index, block in ipairs(assignments.blocks_of(filter)) do
      local token = block.token
      if order[token] == nil then
        tokens = tokens + 1
        order[token] = tokens
      end
      copy.blocks[index] = { group = block.group, active = block.active, items = block.items, token = order[token] }
    end
    out.filters[filter.id] = copy
  end
  for id, refs in pairs(entry.sections or {}) do
    out.sections[id] = {}
    for role, section in pairs(refs) do
      if section == false then
        out.sections[id][role] = false
      elseif not section or not section.valid then
        out.sections[id][role] = 'lost'
      else
        out.sections[id][role] = role_mark(section, platform_index, id, role)
          or (section.group == '' and 'unnamed' or 'named')
      end
    end
  end
  return stable(out)
end

local hub_reads = 0
local read_hub = snapshot.of_hub
snapshot.of_hub = function(hub, planet_supplies)
  hub_reads = hub_reads + 1
  return read_hub(hub, planet_supplies)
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
    for _, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid then
        local groups = {}
        local sections = platform.hub.get_logistic_sections()
        for position = 1, sections.sections_count do
          local group = sections.get_section(position).group
          if group ~= '' then groups[#groups + 1] = group end
        end
        table.sort(groups)
        traces[tostring(platform.index)] = { unit = platform.hub.unit_number, groups = groups }
      end
    end
  end
  return traces
end

local function platform_at(index)
  for _, force in pairs(game.forces) do
    local platform = force.platforms[index]
    if platform and platform.valid and platform.hub and platform.hub.valid then
      return platform
    end
  end
  return nil
end

local function blocks_text(platform)
  local parts = {}
  for id, row in pairs(detail_model.build(platform, snapshot.of_hub(platform.hub)).assignments) do
    local blocks = {}
    for index, block in ipairs(row.blocks) do
      local items, places = {}, board.positions(block.items)
      for position, entry in ipairs(block.items) do
        items[#items + 1] = entry.name .. '|' .. tostring(entry.quality) .. '@' .. tostring(places.position[position]) .. '/' .. tostring(entry.min)
      end
      blocks[index] = table.concat({ block.group or '-', tostring(block.active), tostring(block.missing), table.concat(items, ',') }, '|')
    end
    parts[#parts + 1] = id .. ':' .. table.concat(blocks, ';')
  end
  table.sort(parts)
  return table.concat(parts, '\n')
end

function adapter.register()
  remote.add_interface('shm-orbital-ui-tests', {
    persistence_setup = save_fixture.setup,
    persistence_reorder = save_fixture.reorder,
    persistence_check = save_fixture.check,
    persistence_probe = save_fixture.probe,
    persistence_after_load = function(player_index, platform_index)
      return save_fixture.after_load(player_index, platform_index, applies[platform_index] or 0)
    end,
    persistence_perturb = save_fixture.perturb,
    persistence_deref = save_fixture.deref,
    persistence_unmark = save_fixture.unmark,
    persistence_hub_open = save_fixture.hub_open,
    persistence_hub_capture = save_fixture.hub_capture,
    persistence_hub_back = save_fixture.hub_back,
    persistence_hub_close = save_fixture.hub_close,
    persistence_lose_group = save_fixture.lose_group,
    persistence_lost_group = save_fixture.lost_group,
    persistence_lost_window = save_fixture.lost_window,
    persistence_drop_copy = save_fixture.drop_copy,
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
    debug_reorder_probe = reorder_probe,
    debug_reorder_profile = preview_profile,
    debug_reorder_orders = function(player_index, platform_index, id)
      local player = assert(game.get_player(player_index))
      local platform = assert(player.force.platforms[platform_index])
      local ids, records = assignments.editor_assignments(platform)
      local blocks = {}
      for i, block in ipairs(assignments.blocks_of(assert(records[id]))) do blocks[block.editor_position or i] = i end
      return {assignments = table.concat(ids, ','), blocks = table.concat(blocks, ','), open = gui_engine.modal_open(player_index)}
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
    debug_click = function(player_index, name)
      local player = assert(game.get_player(player_index))
      local element = assert(gui_engine.find_in_window(player, name), 'Missing fixture control: ' .. name)
      return gui_engine.dispatch('on_gui_click', {player_index = player_index, element = element, button = defines.mouse_button_type.left})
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
    debug_v2_legacy = function(hub, specs, damage)
      local platform = hub.surface.platform
      legacy_seed.v2(platform, specs, damage)
      return platform.index
    end,
    debug_v2_dress = function(hub, marks)
      return legacy_seed.dress(hub.surface.platform, marks == true)
    end,
    debug_v2_dress_all = function()
      local dressed = 0
      for _, force in pairs(game.forces) do
        for _, platform in pairs(force.platforms) do
          if platform.valid and platform.hub and platform.hub.valid and storage.v2 and storage.v2[platform.index] then
            dressed = dressed + legacy_seed.dress(platform)
          end
        end
      end
      return dressed
    end,
    debug_cleanup_run = function()
      return section_cleanup.run()
    end,
    debug_cleanup_runs = function()
      return cleanup.runs
    end,
    debug_cleanup_pending = function()
      return section_cleanup.pending()
    end,
    debug_cleanup_fault = function(hub_unit_number)
      cleanup.fault = hub_unit_number
    end,
    debug_first_tick = function()
      return controller.first_tick()
    end,
    persistence_neighbour = function(player_index)
      local player = assert(game.get_player(player_index), 'Missing fixture player')
      local neighbour = assert(player.force.create_space_platform{
        name = 'Persistence neighbour', planet = 'nauvis', starter_pack = 'space-platform-starter-pack',
      }, 'Could not create the neighbouring platform')
      neighbour.apply_starter_pack()
      neighbour.paused = true
      neighbour.hub.destructible = false
      neighbour.hub.request_missing_construction_materials = false
      local sections = neighbour.hub.get_logistic_sections()
      for index = sections.sections_count, 1, -1 do
        if sections.get_section(index).is_manual then sections.remove_section(index) end
      end
      return neighbour.index
    end,
    persistence_upgrade_seed = function(player_index, platform_index, neighbour_index, keep_flag)
      return save_fixture.upgrade_seed(player_index, platform_index, neighbour_index, keep_flag == true)
    end,
    persistence_upgrade_state = function(player_index, platform_index, neighbour_index)
      return save_fixture.upgrade_state(player_index, platform_index, neighbour_index)
    end,
    debug_registry = function(platform_index)
      return registry_text(platform_index)
    end,
    debug_registry_lost = function(platform_index)
      local kept = {}
      for index, entry in pairs(storage.v2 or {}) do
        if index ~= platform_index then kept[index] = entry end
      end
      storage.v2 = kept
    end,
    debug_held = function(platform_index, id)
      local entry = storage.v2 and storage.v2[platform_index]
      local filter = entry and entry.filters[id]
      local refs = entry and entry.sections and entry.sections[id] or {}
      local parts, broken = {}, {}
      for role in pairs(filter and assignments.compiled(filter) or {}) do
        local ref = refs[role]
        parts[#parts + 1] = role .. '=' .. (ref == false and 'full' or ref and ref.valid and ref.index or 'none')
      end
      for role in pairs(filter and filter.broken or {}) do broken[#broken + 1] = role end
      table.sort(parts)
      table.sort(broken)
      return table.concat(parts, ','), table.concat(broken, ',')
    end,
    debug_blocks = function(platform_index)
      return blocks_text(assert(platform_at(platform_index), 'No platform with a hub at index ' .. tostring(platform_index)))
    end,
    debug_slot_stock = function(hub, id, key)
      local supplies = {}
      local row = detail_model.build(hub.surface.platform, snapshot.of_hub(hub, supplies), supplies).assignments[id]
      local live = row.blocks[1].live[key]
      return live.stored, live.incoming
    end,
    debug_restore = function(enabled)
      recovering = enabled == true
    end,
    debug_snapshot_drop = function(platform_index, id, block)
      local entry = assert(storage.v2 and storage.v2[platform_index], 'No registry of platform ' .. tostring(platform_index))
      local record = assert(entry.filters[id], 'No assignment ' .. tostring(id))
      local held = assert(assignments.blocks_of(record)[block or 1], 'No block of the assignment')
      local dropped = held.snapshot ~= nil
      held.snapshot = nil
      return dropped
    end,
    debug_entity_open = save_fixture.hub_open,
    debug_entity_close = save_fixture.hub_close,
    debug_hover_tick = function()
      local tick = hovered.tick
      hovered.tick = nil
      return tick
    end,
    debug_sections = function()
      local problems = {}
      for _, force in pairs(game.forces) do
        for index, platform in pairs(force.platforms) do
          local entry = platform.valid and platform.hub and platform.hub.valid and storage.v2 and storage.v2[index] or nil
          if entry then
            local held, found, lines = {}, {}, {}
            for id, refs in pairs(entry.sections or {}) do
              for role, ref in pairs(refs) do
                if ref and ref ~= false and ref.valid then
                  local key = role_mark(ref, index, id, role)
                  if key then
                    held[key] = (held[key] or 0) + 1
                  else
                    lines[#lines + 1] = 'a held section of assignment ' .. id .. ' carries no marker of role ' .. role
                  end
                end
              end
            end
            local sections = platform.hub.get_logistic_sections()
            for position = 1, sections.sections_count do
              local section = sections.get_section(position)
              local key = own_mark(section, index)
              if key then
                found[key] = (found[key] or 0) + 1
                if section.group ~= '' then
                  lines[#lines + 1] = key .. ' is left in a named group'
                end
              end
            end
            for key, count in pairs(held) do
              if found[key] ~= count then
                lines[#lines + 1] = key .. ' held ' .. count .. ', marked ' .. tostring(found[key] or 0)
              end
            end
            for key, count in pairs(found) do
              if held[key] ~= count then
                lines[#lines + 1] = key .. ' marked ' .. count .. ', held ' .. tostring(held[key] or 0)
              end
            end
            if #lines > 0 then
              table.sort(lines)
              problems['p' .. index] = table.concat(lines, '; ')
            end
          end
        end
      end
      return helpers.table_to_json(problems)
    end,
    debug_slot_writes = function(hub_unit_number)
      if hub_unit_number ~= nil then
        slot_writes.hub = hub_unit_number
        return take_writes(hub_unit_number)
      end
      local unit_number = slot_writes.hub
      slot_writes.hub = nil
      return unit_number and take_writes(unit_number) or { set = 0, clear = 0 }
    end,
    debug_apply_cost = function(hub_unit_number, repeats)
      local target = nil
      for _, force in pairs(game.forces) do
        for _, platform in pairs(force.platforms) do
          if platform.valid and platform.hub and platform.hub.valid and platform.hub.unit_number == hub_unit_number then
            target = platform
          end
        end
      end
      local sink = 0
      local function run(kind, body)
        collectgarbage('collect')
        local profiler = helpers.create_profiler(true)
        profiler.restart()
        local ok, message = pcall(function()
          for _ = 1, repeats do sink = sink + (body() or 0) end
        end)
        profiler.stop()
        log({ '', 'OL_PERF micro-' .. kind .. ' micro total=', profiler, ok and 'ok' or tostring(message) })
      end
      local entry = target and storage.v2[target.index]
      local section = entry and entry.sections and entry.sections[1] and entry.sections[1].hold
      local filter = entry and entry.filters[1]
      run('apply-empty', function() return 0 end)
      run('apply', function() assignments.apply(target) return 0 end)
      run('apply-hub-read', function() return target.hub.get_logistic_sections().sections_count end)
      run('apply-group', function() return section.group == '' and 1 or 0 end)
      run('apply-slot', function() local slot = section.get_slot(1) return slot.min end)
      run('apply-mark', function() return marker.matches(section, target.index, filter.id, filter.kind, assignments.HOLD) and 1 or 0 end)
      run('apply-valid', function() return section.valid and 1 or 0 end)
      return sink
    end,
    debug_loading_scans = function(force_name, location)
      if not force_name then
        planet_supply.add_loading = read_loading
        local result = scan_ticks
        scan_ticks = nil
        return result
      end
      scan_ticks = {}
      planet_supply.add_loading = function(counts, platform, place, cache)
        if place ~= location or platform.force.name ~= force_name then return read_loading(counts, platform, place, cache) end
        local area = cache[force_name] and cache[force_name][place]
        local cold = not (area and area.deliveries)
        local result = read_loading(counts, platform, place, cache)
        area = cache[force_name] and cache[force_name][place]
        if cold and area and area.deliveries then scan_ticks[game.tick] = (scan_ticks[game.tick] or 0) + 1 end
        return result
      end
    end,
    debug_loading_cost = function(label, hubs, repeats)
      local function count(hub, cache)
        return pods.incoming(hub, cache)['iron-plate|normal'] or 0
      end
      local function measure(kind, body)
        collectgarbage('collect')
        local total = 0
        local profiler = helpers.create_profiler()
        for _ = 1, repeats do total = total + body() end
        profiler.stop()
        log({ '', 'OL_PERF loading-' .. label .. '-' .. kind .. ' once total=', profiler })
        return total / repeats
      end
      local first = measure('first', function() return count(hubs[1], {}) end)
      local cache = {}
      count(hubs[1], cache)
      local warm = measure('repeat', function() return count(hubs[1], cache) end)
      local group = measure('warm-group', function()
        local sum = 0
        for _, hub in ipairs(hubs) do sum = sum + count(hub, cache) end
        return sum
      end)
      return first, warm, group
    end,
    debug_recover_cost = function(label, count, repeats)
      local managed = {}
      for _, force in pairs(game.forces) do
        for _, platform in pairs(force.platforms) do
          local entry = platform.valid and platform.hub and platform.hub.valid and storage.v2 and storage.v2[platform.index] or nil
          if entry and entry.filters and next(entry.filters) then
            managed[#managed + 1] = platform
          end
        end
      end
      table.sort(managed, function(a, b) return a.index < b.index end)
      local selected, linked = {}, 0
      for index = 1, math.min(count, #managed) do
        local platform = managed[index]
        selected[#selected + 1] = platform
        if storage.v2[platform.index].links ~= 0 then
          linked = linked + 1
        end
      end
      local sink, force = 0, selected[1] and selected[1].force or nil
      local function run(kind, body)
        collectgarbage('collect')
        local profiler = helpers.create_profiler(true)
        profiler.restart()
        local ok, message = pcall(function()
          for _ = 1, repeats do sink = sink + (body() or 0) end
        end)
        profiler.stop()
        log({ '', 'OL_PERF micro-recover-' .. label .. '-' .. kind .. ' micro total=', profiler, ok and 'ok' or tostring(message) })
      end
      run('empty', function() return 0 end)
      run('names', function() return assignments.group_names(force) and 0 or 1 end)
      run('circle', function()
        local cache, changed = {}, 0
        for _, platform in ipairs(selected) do
          if production_recover(platform, cache) then
            changed = changed + 1
          end
        end
        return changed
      end)
      run('holder-sync', function()
        for _, platform in ipairs(selected) do
          local counts = storage.v2[platform.index].group_counts
          if counts then group_holders.sync(platform, counts) end
        end
      end)
      return linked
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
    debug_modal_open = function(player_index, open)
      local player = assert(game.get_player(player_index))
      if gui_engine.modal_open(player_index) ~= (open ~= false) then
        gui_engine.toggle_modal(player)
      end
    end,
    debug_seed_unbound_overview = function(player_index)
      local player = assert(game.get_player(player_index))
      local frame = assert(player.gui.screen.shm_ol_overview)
      assert(gui_engine.modal_open(player_index) and frame.visible and player.opened == frame)
      player.opened = nil
      local requests = storage.model.focus_requests
      if requests then
        requests[player_index] = nil
        if not next(requests) then storage.model.focus_requests = nil end
      end
    end,
    debug_stock_widgets = function(player_index, platform_index, id)
      local player = assert(game.get_player(player_index))
      model.set_expanded(player_index, player.force.name, platform_index, true)
      return gui_engine.find_in_window(player, 'shm_ol_v2_quota_' .. platform_index .. '_' .. id .. '_1__slot_1'),
        gui_engine.find_in_window(player, 'shm_ol_assignment_status')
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
      assignments.apply = production_apply
      assignments.recover_groups = production_recover
      controller.meter = part_meter
      dispatcher.meter = part_meter
      script.on_event(defines.events.on_tick, perf_tick)
      script.on_nth_tick(controller.SLICE_TICKS, perf_slice)
    end,
    perf_stop = function()
      perf_running = false
      assignments.apply = counting_apply
      assignments.recover_groups = switched_recover
      controller.meter = nil
      dispatcher.meter = nil
    end,
  })
end

return adapter
