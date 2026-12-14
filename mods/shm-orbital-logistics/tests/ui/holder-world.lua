local EMPTY, HIDDEN, VISIBLE, SHARED = 'A Empty', 'B Holder', 'C Visible', 'D Shared'
local RENAMED = 'E Renamed'
local CHEST = 'requester-chest'
local READS = 1000
local options = require('run-options')
local first_tick
local lifecycle

local function mark(text)
  log('HOLDER ' .. options.run_id .. ' ' .. text)
end

local function members(force, name)
  local group = force.get_logistic_group(name)
  return group and #group.members or -1
end

local function surface_for(force, name)
  local surface = game.create_surface(name, {width = 32, height = 32})
  surface.request_to_generate_chunks({0, 0}, 0)
  surface.force_generate_chunk_requests()
  force.set_surface_hidden(surface, true)
  assert(force.get_surface_hidden(surface))
  return surface
end

local function chest(surface, force, x)
  local position = {x, 0}
  surface.set_tiles({{name = 'landfill', position = position}})
  local entity = assert(surface.create_entity{name = CHEST, position = position, force = force})
  entity.operable, entity.minable_flag, entity.destructible = false, false, false
  return entity
end

local function disabled(entity, group)
  local section = assert(entity.get_logistic_sections().add_section(group))
  section.active = false
  assert(section.valid and section.is_manual and not section.active and section.group == group)
  return section
end

local function set_iron(section, minimum)
  section.set_slot(1, {value = {type = 'item', name = 'iron-plate', quality = 'normal'}, min = minimum})
end

local function section_limit(holder)
  local sections = holder.get_logistic_sections()
  local initial = sections.sections_count
  local default = assert(sections.get_section(1))
  assert(initial == 1 and default.is_manual and default.active and default.group == '' and default.filters_count == 0)
  for _ = initial + 1, 256 do
    if not sections.add_section() then break end
  end
  local limit = sections.sections_count
  assert(limit == 100 and sections.add_section() == nil, 'Requester section limit changed')
  for index = limit, initial + 1, -1 do assert(sections.remove_section(index)) end
  mark('capacity initial=' .. initial .. ' total=' .. limit .. ' overflow=nil')
end

local function measure_reads(holder, size)
  local force = holder.force
  local sections = holder.get_logistic_sections()
  local first = assert(sections.get_section(1))
  local name = first.group
  assert(#force.get_logistic_groups() == size and #force.get_logistic_group(name).members == 1)
  local function measure(label, read)
    collectgarbage('collect')
    local elapsed = helpers.create_profiler()
    local observed
    for _ = 1, READS do observed = read() end
    elapsed.stop()
    assert(observed ~= nil)
    log({'', 'HOLDER ' .. options.run_id .. ' profile groups=' .. size .. ' x' .. READS .. ' ' .. label .. ' ', elapsed})
  end
  for _ = 1, 3 do
    measure('loop', function() return name end)
    measure('section.group', function() return first.group end)
    measure('get_logistic_group', function() return force.get_logistic_group(name) end)
    measure('get_logistic_groups', function() return force.get_logistic_groups() end)
  end
end

local function profile(surface)
  local force = game.create_force('holder-profile')
  local holder = chest(surface, force, 3)
  local sections = holder.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do assert(sections.remove_section(index)) end
  for index = 1, 100 do
    set_iron(disabled(holder, string.format('Group %03d', index)), index)
    if index == 1 or index == 100 then measure_reads(holder, index) end
  end
end

local function start_lifecycle(surface)
  local destination = game.create_force('holder-destination')
  local removed = chest(surface, destination, 5)
  local reference = disabled(removed, 'Destroyed')
  assert(members(destination, 'Destroyed') == 1 and removed.destroy())
  mark('destroy entity=' .. tostring(removed.valid) .. ' section=' .. tostring(reference.valid)
    .. ' members=' .. members(destination, 'Destroyed'))
  assert(not removed.valid and not reference.valid)

  local temporary = surface_for(destination, 'holder-temporary')
  local doomed = chest(temporary, destination, 0)
  local lost = disabled(doomed, 'Surface removed')
  assert(members(destination, 'Surface removed') == 1 and game.delete_surface(temporary))

  local source = game.create_force('holder-source')
  source.set_surface_hidden(surface, true)
  local moving = chest(surface, source, 7)
  local unique, collision = disabled(moving, 'Incoming'), disabled(moving, 'Common')
  local existing = disabled(chest(surface, destination, 9), 'Common')
  set_iron(unique, 11)
  set_iron(collision, 7)
  set_iron(existing, 31)
  assert(members(source, 'Incoming') == 1 and members(source, 'Common') == 1
    and members(destination, 'Common') == 1 and members(destination, 'Incoming') == -1)
  game.merge_forces(source, destination)
  return {surface = temporary, doomed = doomed, lost = lost, from = source, to = destination,
    moving = moving, unique = unique, collision = collision, existing = existing}
end

local function finish_lifecycle(state)
  local force = state.to
  mark('delete-surface surface=' .. tostring(state.surface.valid) .. ' entity=' .. tostring(state.doomed.valid)
    .. ' section=' .. tostring(state.lost.valid) .. ' members=' .. members(force, 'Surface removed'))
  mark('destroy after 30 ticks members=' .. members(force, 'Destroyed'))
  assert(not state.surface.valid and not state.doomed.valid and not state.lost.valid)
  assert(members(force, 'Destroyed') == 0 and members(force, 'Surface removed') == 0)
  assert(not state.from.valid and state.moving.valid and state.moving.force == force)
  mark('merge old section references valid=' .. tostring(state.unique.valid) .. '/' .. tostring(state.collision.valid)
    .. ' destination reference valid=' .. tostring(state.existing.valid))
  assert(not state.unique.valid and not state.collision.valid and state.existing.valid)
  mark('merge members incoming/common=' .. members(force, 'Incoming') .. '/' .. members(force, 'Common')
    .. ' hidden=' .. tostring(force.get_surface_hidden(state.moving.surface)))
  local moved = state.moving.get_logistic_sections()
  assert(members(force, 'Incoming') == 1 and members(force, 'Common') == 2)
  assert(not force.get_surface_hidden(state.moving.surface) and not state.existing.active and state.existing.get_slot(1).min == 31)
  local expected = {Incoming = 11, Common = 31}
  for index = 2, moved.sections_count do
    local section = moved.get_section(index)
    mark('merge moved section=' .. index .. ' group=' .. section.group .. ' active=' .. tostring(section.active)
      .. ' min=' .. tostring(section.get_slot(1).min))
    assert(expected[section.group] and not section.active and section.get_slot(1).min == expected[section.group])
    expected[section.group] = nil
  end
  assert(next(expected) == nil)
end

local function prepare(player)
  local force = player.force
  force.research_all_technologies()
  local platform = assert(force.create_space_platform{
    name = 'Holder probe', planet = 'nauvis', starter_pack = 'space-platform-starter-pack'
  })
  platform.apply_starter_pack()
  local hub = assert(platform.hub)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    if sections.get_section(index).is_manual then sections.remove_section(index) end
  end
  storage.visible = assert(sections.add_section(SHARED))
  set_iron(storage.visible, 17)
  assert(sections.add_section(VISIBLE))
  force.create_logistic_group(EMPTY)
  force.create_logistic_group(HIDDEN)

  local surface = surface_for(force, 'holder-probe')
  local holder = chest(surface, force, 0)
  section_limit(holder)
  storage.holder = holder
  storage.only = disabled(holder, HIDDEN)
  set_iron(storage.only, 23)
  storage.shared = disabled(holder, SHARED)
  storage.only.multiplier, storage.shared.multiplier = 3, 2
  if options.negative then
    storage.only.group = ''
    storage.shared.group = ''
  end
  assert(force.get_logistic_group(HIDDEN).filters[1].min == 23 and force.get_logistic_group(SHARED).filters[1].min == 17)
  storage.unit, storage.run_id = holder.unit_number, options.run_id
  local point = assert(holder.get_logistic_point(defines.logistic_member_index.logistic_container))
  assert(surface.count_entities_filtered{type = 'roboport'} == 0)
  local inactive = #(point.filters or {})
  storage.only.active = true
  local active = #(point.filters or {})
  storage.only.active = false
  mark('compiled filters off/on/off=' .. inactive .. '/' .. active .. '/' .. #(point.filters or {}))
  assert(inactive == 0 and active == 1 and #(point.filters or {}) == 0)
  mark('prototypes requester=' .. tostring(prototypes.entity[CHEST] ~= nil)
    .. ' logistic-group-holder name/type=' .. tostring(prototypes.entity['logistic-group-holder'] ~= nil)
    .. '/' .. tostring(defines.prototypes.entity['logistic-group-holder'] ~= nil))
  mark('members empty/hidden/visible/shared=' .. table.concat({
    members(force, EMPTY), members(force, HIDDEN), members(force, VISIBLE), members(force, SHARED)
  }, '/'))
  player.set_controller{type = defines.controllers.remote, surface = hub.surface, position = hub.position}
  player.opened = hub
  assert(player.opened == hub)
  profile(surface)
  lifecycle = start_lifecycle(surface)
end

local function check_held(section, group, minimum, multiplier)
  local holder = storage.holder
  assert(section.valid and section.owner == holder and section == holder.get_logistic_sections().get_section(section.index))
  assert(section.is_manual and not section.active and section.group == group and section.multiplier == multiplier)
  local filter = section.get_slot(1)
  assert(filter.value.name == 'iron-plate' and filter.min == minimum)
end

local function check_groups(phase)
  local holder = storage.holder
  local force = holder.force
  mark(phase .. ' deleted group=' .. string.format('%q', storage.only.group) .. ' members=' .. members(force, HIDDEN)
    .. ' renamed group=' .. string.format('%q', storage.shared.group) .. ' old/new=' .. members(force, SHARED) .. '/' .. members(force, RENAMED))
  check_held(storage.only, '', 23, 3)
  check_held(storage.shared, RENAMED, 17, 2)
  assert(members(force, HIDDEN) == -1 and members(force, SHARED) == -1 and members(force, RENAMED) == 2)
  assert(storage.visible.valid and storage.visible.group == RENAMED and storage.visible.active)
end

script.on_event(defines.events.on_tick, function(event)
  if script.test_arg then
    assert(script.test_arg == 'holder' and storage.run_id == options.run_id)
    local holder = storage.holder
    assert(holder.valid and holder.unit_number == storage.unit and holder.name == CHEST and holder.force.get_surface_hidden(holder.surface))
    assert(not holder.operable and not holder.minable_flag and not holder.destructible)
    check_groups('cold')
    mark('cold verified')
    script.finish_test(true)
    return
  end
  if not first_tick then
    local player = game.connected_players[1]
    if not player then return end
    assert(not game.simulation and not game.is_multiplayer() and not storage.run_id)
    first_tick = event.tick
    prepare(player)
  elseif event.tick == first_tick + 1 then
    mark('destroy next tick members=' .. members(lifecycle.to, 'Destroyed'))
  elseif event.tick == first_tick + 30 then
    finish_lifecycle(lifecycle)
    mark('window ready')
  elseif storage.visible.group == RENAMED and not storage.saving then
    check_groups('before save')
    storage.saving = true
    mark('saving')
    game.auto_save('holder')
  end
end)
