local filters = require('prototypes.filters')
local marker = require('prototypes.marker')
local vanilla_groups = require('prototypes.vanilla_groups')
local detail_model = require('src.gui.modal.shared.detail_model')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local section_cleanup = require('prototypes.section_cleanup')
local holders = require('prototypes.group_holders')
local seed = require('tests.ui.legacy-seed')

local PLANETS = { nauvis = true, fulgora = true }

local function world()
  local force = { name = 'player', platforms = {} }
  local groups = {}
  local w = { groups = groups, refreshes = {}, attempts = 0, closed = 0, writes = 0, reads = 0 }
  local function copy(slots)
    local copied = {}
    for index, slot in pairs(slots) do copied[index] = slot end
    return copied
  end
  local function unseat(member)
    local group = member.link ~= '' and groups[member.link] or nil
    if group then
      for position, other in ipairs(group.members) do
        if other == member then table.remove(group.members, position) break end
      end
    end
    member.slots = copy(group and group.filters or member.slots)
  end
  force.get_logistic_group = function(name) return groups[name] end
  force.get_logistic_groups = function() return filters.sorted_names(groups) end
  force.create_logistic_group = function(name) groups[name] = { filters = {}, members = {} } end
  force.delete_logistic_group = function(name)
    local group = groups[name]
    groups[name] = nil
    for _, member in ipairs(group and copy(group.members) or {}) do
      if member.slots then
        member.slots = copy(group.filters)
        member.link = ''
      end
    end
  end
  local function attach_sections(hub)
    local sections = { sections_count = 0 }
    local real_hub = hub.type == 'space-platform-hub'
    hub.get_logistic_sections = function() return sections end
    sections.get_section = function(i)
      if real_hub then w.reads = w.reads + 1 end
      return sections[i]
    end
    sections.add_section = function(name)
      if real_hub then w.attempts = w.attempts + 1 end
      if (real_hub and w.full) or sections.sections_count >= 100 then return nil end
      local member = { link = '', owner = hub, valid = true, is_manual = true, active = true, slots = {},
        index = sections.sections_count + 1 }
      local function held()
        return member.link ~= '' and groups[member.link].filters or member.slots
      end
      local function written(i)
        w.writes = w.writes + 1
        if w.on_write then w.on_write(member, i) end
      end
      local function join(name)
        if name == member.link then return end
        unseat(member)
        member.link = name
        if name == '' then return end
        local group = groups[name]
        if group then
          member.slots = {}
        else
          group = { filters = member.slots, members = {} }
          groups[name] = group
        end
        table.insert(group.members, member)
      end
      member.set_slot = function(i, slot)
        held()[i] = slot
        written(i)
      end
      member.clear_slot = function(i)
        held()[i] = nil
        written(i)
      end
      member.get_slot = function(i) return held()[i] end
      setmetatable(member, {
        __index = function(_, key)
          if key == 'group' then return member.link end
          if key == 'filters' then return held() end
          if key == 'filters_count' then
            local count = 0
            for at in pairs(held()) do
              if at > count then count = at end
            end
            return count
          end
        end,
        __newindex = function(self, key, value)
          if key == 'group' then join(value) return end
          if key ~= 'filters' then rawset(self, key, value) return end
          local function install(slots)
            if member.link ~= '' then groups[member.link].filters = slots else member.slots = slots end
          end
          if w.fail_write then
            w.fail_write = false
            install({})
            error('Filter write failed')
          end
          if w.ignore_write then return end
          install(value)
        end,
      })
      join(type(name) == 'string' and name or '')
      sections.sections_count = member.index
      sections[member.index] = member
      return member
    end
    sections.remove_section = function(i)
      local member = table.remove(sections, i)
      member.valid = false
      sections.sections_count = sections.sections_count - 1
      for pos = i, sections.sections_count do sections[pos].index = pos end
      local group = member.link ~= '' and groups[member.link] or nil
      for position, other in ipairs(group and group.members or {}) do
        if other == member then table.remove(group.members, position) break end
      end
    end
  end
  function w.add_platform(index)
    local hub = { valid = true, name = 'space-platform-hub', type = 'space-platform-hub', force = force, providing_to_other_platforms = false }
    attach_sections(hub)
    force.platforms[index] = { index = index, force = force, hub = hub, valid = true, scheduled_for_deletion = 0 }
    hub.surface = { platform = force.platforms[index] }
    return force.platforms[index]
  end
  for index = 1, 2 do w.add_platform(index) end
  w.platform, w.other, w.player = force.platforms[1], force.platforms[2], { index = 1, force = force }
  storage = {}
  settings = { global = { [filters.SETTING] = { value = false } } }
  game = { tick = 72, forces = { force }, surfaces = {}, get_player = function() return w.player end }
  force.set_surface_hidden = function(surface, hidden) surface.hidden = hidden end
  game.create_surface = function(name)
    local surface = { valid = true, name = name, is_chunk_generated = function() return true end }
    game.surfaces[name] = surface
    surface.create_entity = function(args)
      assert_eq(args.name, holders.NAME)
      local chest = { valid = true, name = args.name, type = 'logistic-container', force = args.force, surface = surface }
      attach_sections(chest)
      local sections = chest.get_logistic_sections()
      sections.add_section()
      chest.destroy = function()
        for i = sections.sections_count, 1, -1 do sections.remove_section(i) end
        chest.valid = false
      end
      return chest
    end
    return surface
  end
  prototypes = { item = {}, space_location = {} }
  apply.refresh_force = function(...) w.refreshes[#w.refreshes + 1] = { ... } end
  apply.mount_amount = function(_, props) w.amount = props end
  apply.mount_group = function(_, props) w.group = props end
  apply.unmount_amount = function() w.closed = w.closed + 1 end
  return w
end

local function confirm(props, value)
  return apply.confirm_amount({ props = props, get = function() return value end })
end

local function item_of(section)
  for index, slot in pairs(section.filters) do
    if index > 1 and slot.value and slot.value.type == 'item' then return slot end
  end
end

local function stocked_group()
  return { members = {}, filters = {
    [2] = { value = { type = 'item', name = 'iron', quality = 'rare', comparator = '=' }, min = 5, max = 80, import_from = 'nauvis' },
    [5] = { value = { type = 'virtual', name = 'signal-A' }, min = 3 },
  } }
end

describe('assignment edits through the registry and editor', function()
  it('reads without allocating and edits a save without blocks, qualities or an ID counter', function()
    local w = world()
    local p = w.platform
    assert_eq(filters.list(p), {})
    assert_nil(filters.notice(p, 1))
    assert_eq(filters.next_id(p), 1)
    assert_nil(storage.v2)
    local legacy = { id = 5, kind = 'depot', from = {}, to = {}, proxy = true, items = { { name = 'ore', min = 12, pos = 4 } } }
    storage.v2 = { [p.index] = { filters = { [5] = legacy } } }
    assert_eq(filters.next_id(p), 6)
    assert_true(apply.open_amount(w.player, p.index, 5, 1, 4))
    assert_eq(w.amount.quality, 'normal')
    apply.assignment_patch(w.player, p.index, 5, { proxy = false })
    assert_false(filters.list(p)[1].proxy)
    assert_true(confirm(w.amount, 21))
    assert_eq(filters.block(p, 5, 1).items, { { name = 'ore', min = 21, quality = 'normal', pos = 4 } })
    assert_eq(apply.assignment_add(w.player, p.index), 6)
    local list = filters.list(p)
    assert_eq({ list[1].id, list[2].id, list[2].name, #list[2].blocks }, { 5, 6, 'Assignment 6', 1 })
    filters.set(p, { id = 2, kind = 'reserve' })
    list = filters.list(p)
    assert_eq({ list[1].id, list[2].id, list[3].id, filters.next_id(p) }, { 2, 5, 6, 7 })
    assert_eq(w.refreshes[#w.refreshes], { 'player', p.index })
    assert_eq(w.attempts, 0)
  end)

  it('rejects manual claims in either ID order but reconciles external conflicts by ID and restores released pairs', function()
    local w = world()
    local p = w.platform
    local earlier = filters.set(p, { id = 2, kind = 'reserve', source = 'platforms' })
    local later = filters.set(p, { id = 5, kind = 'reserve', items = { { name = 'iron', min = 12 } } })
    local version = filters.version(p)
    assert_false(apply.board_pick(w.player, p.index, earlier, 1, 'iron', nil, 1))
    assert_nil(w.amount)
    assert_eq(filters.notice(p, earlier), { item = 'iron|normal', other = later, tick = 72, reason = 'source' })
    assert_eq(filters.version(p), version)
    assert_true(apply.board_pick(w.player, p.index, earlier, 1, 'iron', 'rare', 1))
    assert_false(apply.board_quality(w.player, p.index, earlier, 1, 1, 'normal'))
    assert_false(apply.board_set(w.player, p.index, later, 1, { { name = 'iron', quality = 'rare' } }))
    assert_eq(filters.notice(p, later).other, earlier)
    w.groups.Cargo = { members = {}, filters = { { value = { name = 'iron' } } } }
    assert_false(apply.group_set(w.player, p.index, earlier, 1, 'Cargo', false))
    apply.assignment_patch(w.player, p.index, earlier, { blocks = { { active = false, group = 'Cargo' } } })
    assert_false(apply.block_active(w.player, p.index, earlier, 1, true))
    assert_false(filters.block(p, earlier, 1).active)
    assert_false(apply.assignment_patch(w.player, p.index, earlier, { blocks = { { group = 'Cargo' } } }))
    local native = w.groups.Cargo.filters
    w.groups.Cargo.filters = {}
    assert_true(apply.block_active(w.player, p.index, earlier, 1, true))
    w.groups.Cargo.filters = native
    assert_true(filters.refresh_group(p.force, 'Cargo'))
    assert_eq(filters.list(p)[2].items, {})
    assert_eq(filters.list(p)[2].duplicates, { ['iron|normal'] = earlier })
    assert_nil(filters.notice(p, earlier))
    assert_true(apply.assignment_remove(w.player, p.index, earlier))
    assert_eq(filters.list(p)[1].items, { { name = 'iron', quality = 'normal', min = 12 } })
    assert_eq(filters.list(p)[1].duplicates, {})
  end)

  it('a delayed confirmation, swap, remove or drag never edits the other quality now on the slot', function()
    local w = world()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', items = {
      { name = 'iron', min = 5 }, { name = 'iron', quality = 'rare', min = 80 },
    } })
    assert_true(apply.open_amount(w.player, p.index, id, 1, 1))
    local props = w.amount
    assert_true(apply.board_move(w.player, p.index, id, 1, 1, 2, 'iron', 'normal'))
    assert_false(confirm(props, 123))
    assert_eq(w.closed, 1)
    assert_false(apply.board_swap(w.player, p.index, id, 1, 1, 'coal', nil, props.item, props.quality, props.block_guard))
    assert_false(apply.board_quality(w.player, p.index, id, 1, 1, 'epic', props.item, props.quality, props.block_guard))
    local amount = require('src.gui.modal.feat.amount_gui')
    local ctx = { props = props }
    amount.actions.swap(ctx, { element = { elem_value = { name = 'coal' } } })
    amount.actions.quality(ctx, { element = { elem_value = 'uncommon' } })
    assert_eq(w.closed, 3)
    assert_true(w.amount == props)
    assert_false(apply.board_move(w.player, p.index, id, 1, 1, 4, 'iron', 'normal'))
    assert_false(apply.board_remove(w.player, p.index, id, 1, 1, 'iron', nil))
    assert_false(apply.board_pick(w.player, p.index, id, 1, 'coal', nil, 1))
    assert_eq(filters.block(p, id, 1).items, {
      { name = 'iron', quality = 'rare', min = 80, pos = 1 }, { name = 'iron', quality = 'normal', min = 5, pos = 2 },
    })
    assert_true(apply.board_remove(w.player, p.index, id, 1, 1, 'iron', 'rare'))
    assert_eq(filters.block(p, id, 1).items[1].pos, 2)
  end)

  it('refreshes an ordinary player group starting with a gear when its native filters change', function()
    local w = world()
    local name = '⚙ Cargo'
    w.groups[name] = stocked_group()
    local id = filters.set(w.platform, { kind = 'reserve', blocks = {{ group = name }} })
    w.groups[name].filters = {{ value = { name = 'copper' }, min = 30 }}
    assert_true(filters.on_group_changed({ section = { valid = true, group = name, owner = w.platform.hub } }))
    assert_eq(filters.list(w.platform)[1].items, {{name = 'copper', quality = 'normal', min = 30}})
    local service = seed.group_name(w.platform.index, {id = id, kind = 'reserve', name = ''}, filters.HOLD)
    assert_false(filters.on_group_changed({section = {valid = true, group = service, owner = w.platform.hub}}))
  end)

  it('a shifted inline block with the very same pair is not the target of an old amount or group popup', function()
    local w = world()
    local p = w.platform
    w.groups.Keep = stocked_group()
    local id = filters.set(p, { kind = 'reserve', blocks = {
      { items = { { name = 'iron', min = 40 } } }, { items = { { name = 'iron', min = 50 } } },
    } })
    apply.open_amount(w.player, p.index, id, 1, 1)
    apply.open_group(w.player, p.index, id, 1)
    apply.block_remove(w.player, p.index, id, 1)
    assert_false(confirm(w.amount, 90))
    assert_false(apply.board_move(w.player, p.index, id, 1, 1, 2, 'iron', 'normal', w.amount.block_guard))
    assert_false(apply.board_remove(w.player, p.index, id, 1, 1, 'iron', 'normal', w.amount.block_guard))
    assert_false(apply.group_set(w.player, p.index, id, 1, 'Keep', false, w.group.block_guard, w.group.groups))
    assert_false(apply.group_delete(w.player, 'Keep', w.group))
    assert_true(w.groups.Keep ~= nil)
    assert_eq(filters.block(p, id, 1).items[1].min, 50)
    assert_nil(filters.block(p, id, 1).group)
  end)

  it('an untouched or refused edit leaves all vanilla fields alone; a committed edit refreshes every linked platform', function()
    local w = world()
    local p, other = w.platform, w.other
    w.groups.Cargo = stocked_group()
    local id = filters.set(p, { kind = 'reserve', blocks = { { group = 'Cargo' } } })
    filters.set(other, { kind = 'reserve', blocks = { { group = 'Cargo' } } })
    apply.open_amount(w.player, p.index, id, 1, 2)
    local raw = w.groups.Cargo.filters
    raw[2].min = 18
    assert_true(confirm(w.amount, 5))
    assert_eq(raw[2].min, 18)
    assert_true(vanilla_groups.write(p.hub, 'Cargo', vanilla_groups.read(p.force, 'Cargo')))
    assert_true(apply.board_min(w.player.index, p.index, id, 1, 2, 18))
    assert_eq(w.attempts, 0)
    assert_eq(w.refreshes, {})
    w.full = true
    assert_false(apply.board_move(w.player, p.index, id, 1, 2, 6))
    assert_false(apply.group_set(w.player, p.index, id, 1, 'New', false))
    assert_false(apply.group_set(w.player, p.index, id, 1, 'Renamed', true))
    assert_nil(w.groups.New)
    assert_nil(w.groups.Renamed)
    assert_true(w.groups.Cargo.filters == raw)
    assert_eq({ raw[2].max, raw[2].import_from, raw[5].value.type }, { 80, 'nauvis', 'virtual' })
    assert_eq(filters.block(p, id, 1).group, 'Cargo')
    assert_eq(w.refreshes, {})
    w.full = false
    w.fail_write = true
    assert_false(apply.board_min(w.player.index, p.index, id, 1, 2, 200))
    assert_true(w.groups.Cargo.filters == raw)
    assert_false(vanilla_groups.busy)
    w.ignore_write = true
    assert_false(apply.board_move(w.player, p.index, id, 1, 2, 6))
    assert_false(apply.group_set(w.player, p.index, id, 1, 'Uncopied', true))
    assert_nil(w.groups.Uncopied)
    assert_eq(filters.block(p, id, 1).group, 'Cargo')
    assert_true(w.groups.Cargo.filters == raw)
    w.ignore_write = false
    assert_true(apply.board_min(w.player.index, p.index, id, 1, 2, 200))
    assert_eq(filters.list(other)[1].items[1].min, 200)
    assert_eq(filters.list(p)[1].items[1].min, 200)
    assert_eq(w.refreshes, { { 'player' } })
    assert_eq(p.hub.get_logistic_sections().sections_count, 0)
  end)

  it('a stale group selection neither recreates a deleted group nor attaches a different newly created group', function()
    local w = world()
    local p = w.platform
    local id = filters.add(p)
    w.groups.Old = stocked_group()
    apply.open_group(w.player, p.index, id, 1)
    w.groups.Old, w.groups.New = nil, stocked_group()
    local props = w.group
    assert_false(apply.group_set(w.player, p.index, id, 1, 'Old', false, props.block_guard, props.groups))
    assert_false(apply.group_set(w.player, p.index, id, 1, 'New', false, props.block_guard, props.groups))
    assert_false(apply.group_delete(w.player, 'New', props))
    assert_nil(w.groups.Old)
    assert_nil(filters.block(p, id, 1).group)
    assert_eq(w.attempts, 0)
    assert_true(apply.group_set(w.player, p.index, id, 1, 'New', false))
    apply.open_group(w.player, p.index, id, 1)
    w.groups.New = nil
    props = w.group
    assert_false(apply.group_set(w.player, p.index, id, 1, 'Copy', false, props.block_guard, props.groups))
    assert_eq(filters.block(p, id, 1).group, 'New')
    assert_nil(w.groups.Copy)
  end)

  it('keeps the list of force groups unchanged while assignments take, displace and lose their sections', function()
    local w = world()
    local p = w.platform
    settings.global[filters.SETTING].value = true
    filters.set(p, { id = 2, kind = 'reserve', source = 'platforms' })
    filters.set(p, { id = 5, kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 15 } } })
    local entry = storage.v2[p.index]
    assert_eq(w.groups, {})
    assert_nil(entry.sections[2].hold)
    assert_eq(item_of(entry.sections[5].hold).value.name, 'ore')
    apply.assignment_patch(w.player, p.index, 2, { blocks = { { items = { { name = 'ore', min = 25 } } } } })
    assert_eq(item_of(entry.sections[2].hold).value.name, 'ore')
    assert_nil(entry.sections[5].hold)
    apply.assignment_remove(w.player, p.index, 2)
    assert_nil(entry.sections[2])
    assert_eq(item_of(entry.sections[5].hold).value.name, 'ore')
    assert_eq(filters.list(p)[1].items[1].min, 15)
    assert_eq({ w.groups, p.hub.get_logistic_sections().sections_count }, { {}, 1 })
  end)

  it('renaming rolls back moved members on failure and keeps raw filters and all assignment links on success', function()
    local w = world()
    local p = w.platform
    local old = stocked_group()
    w.groups.Old = old
    local fail = true
    for i = 1, 2 do
      local group = 'Old'
      old.members[i] = setmetatable({ owner = p.hub, valid = true }, {
        __index = function(_, key) if key == 'group' then return group end end,
        __newindex = function(_, _, name)
          if fail and i == 2 then error('Member cannot be reassigned') end
          group = name
        end,
      })
    end
    local id = filters.set(p, { kind = 'reserve', blocks = { { group = 'Old' }, { group = 'Old' } } })
    local other_id = filters.set(w.other, { kind = 'reserve', blocks = { { group = 'Old' } } })
    assert_false(apply.group_set(w.player, p.index, id, 1, 'New', true))
    assert_eq({ old.members[1].group, old.members[2].group }, { 'Old', 'Old' })
    assert_nil(w.groups.New)
    assert_true(w.groups.Old == old)
    assert_false(vanilla_groups.busy)
    assert_eq(filters.block(p, id, 2).group, 'Old')
    assert_eq(filters.block(w.other, other_id, 1).group, 'Old')
    fail = false
    w.other.hub = nil
    assert_true(apply.group_set(w.player, p.index, id, 1, 'New', true))
    assert_nil(w.groups.Old)
    assert_eq(w.groups.New.filters, old.filters)
    assert_eq({ old.members[1].group, old.members[2].group }, { 'New', 'New' })
    assert_eq(filters.block(p, id, 2).group, 'New')
    assert_eq(filters.block(w.other, other_id, 1).group, 'New')
    assert_true(apply.group_delete(w.player, 'New'))
    assert_nil(w.groups.New)
    local first, second = filters.block(p, id, 1), filters.block(p, id, 2)
    assert_nil(first.group)
    assert_nil(second.group)
    assert_true(first.items ~= second.items and first.items[1] ~= second.items[1])
    assert_eq(filters.block(w.other, other_id, 1).items, { { name = 'iron', quality = 'rare', min = 5, pos = 2 } })
  end)

  it('edits, migration and controller passes leave the disabled hub alone; enabling installs the current assignments', function()
    local w = world()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local sections = p.hub.get_logistic_sections()
    controller.migrate()
    assert_true(apply.board_min(w.player.index, p.index, id, 1, 1, 17))
    controller.pass()
    controller.slice({ tick = 60 })
    assert_eq(w.attempts, 0)
    assert_false(p.hub.providing_to_other_platforms)
    assert_nil(storage.dispatch)
    settings.global[filters.SETTING].value = true
    controller.on_setting_changed({ setting = filters.SETTING })
    assert_eq(sections.sections_count, 1)
    assert_eq(sections[1].filters[2].value.name, 'ore')
    assert_eq(sections[1].filters[1].value.type, 'virtual')
    assert_eq(filters.list(p)[1].items[1].min, 17)
  end)

  it('completed and expired focus requests stop looking the player up on subsequent ticks', function()
    local w = world()
    local reads, focused = 0, 0
    game.get_player = function()
      reads = reads + 1
      return w.player
    end
    apply.find_element = function(_, name)
      if name == 'ready' then return { focus = function() focused = focused + 1 end } end
    end
    apply.focus(w.player.index, 'ready')
    game.tick = game.tick + 1
    apply.on_tick()
    apply.on_tick()
    assert_eq({ focused, reads }, { 1, 1 })
    apply.focus(w.player.index, 'missing')
    game.tick = game.tick + 1
    apply.on_tick()
    game.tick = game.tick + 10
    apply.on_tick()
    apply.on_tick()
    assert_eq({ focused, reads }, { 1, 3 })
  end)
end)

local function enabled()
  local w = world()
  settings.global[filters.SETTING].value = true
  filters.circle_done()
  return w
end

describe('shared item quotas on a platform', function()
  local key = 'iron|normal'

  local function block(min, quality)
    return { items = { { name = 'iron', min = min, quality = quality } } }
  end

  local function reserve(p, id, blocks)
    return filters.set(p, { kind = 'reserve', id = id, source = 'planet', from = { nauvis = true }, blocks = blocks })
  end

  it('uses one physical owner by ID across blocks and assignments, retains other qualities and transfers ownership on deletion', function()
    local w = enabled()
    local p = w.platform
    p.space_location = { name = 'nauvis' }
    local b = reserve(p, 8, { block(20), block(7, 'rare') })
    local a = reserve(p, 3, { block(60), block(40) })
    local registry = storage.v2[p.index]
    local function request(id) return registry.sections[id].req_nauvis end
    local function target(total, first, second)
      local quota = filters.shared_quota(p, a, key)
      assert_eq(quota, { total = total, by_id = { [a] = first, [b] = second } })
      assert_true(quota == filters.shared_quota(p, b, key))
      assert_eq({ request(a).get_slot(2).min, request(a).active, registry.sections[a].hold.active }, { total, true, false })
      assert_eq({ request(b).get_slot(2).min, request(b).get_slot(2).value.quality, request(b).get_slot(3) }, { 7, 'rare', nil })
      assert_eq(p.hub.get_logistic_sections().sections_count, 4)
    end
    target(120, 100, 20)
    assert_nil(filters.shared_quota(p, b, 'iron|rare'))
    assert_nil(filters.shared_quota(p, 99, key))
    local original = filters.shared_quota(p, a, key)
    local function guard(i) return filters.block_guard(filters.block(p, a, i), i) end
    local writes = w.writes
    assert_true(filters.block_move(p, a, 2, guard(2), 1, guard(1)))
    assert_true(filters.assignment_move(p, a, b))
    assert_true(original == filters.shared_quota(p, a, key))
    assert_eq(w.writes, writes)
    target(120, 100, 20)
    assert_true(filters.block_active(p, a, 2, false))
    target(80, 60, 20)
    assert_eq({ filters.block(p, a, 1).items[1].min, filters.block(p, a, 2).items[1].min, filters.block(p, b, 1).items[1].min }, { 60, 40, 20 })
    assert_true(filters.block_active(p, b, 1, false))
    assert_nil(filters.shared_quota(p, a, key))
    assert_eq(request(a).get_slot(2).min, 60)
    assert_true(filters.block_active(p, a, 2, true))
    assert_eq(filters.shared_quota(p, a, key), { total = 100, by_id = { [a] = 100 } })
    assert_nil(filters.shared_quota(p, b, key))
    assert_true(filters.block_active(p, b, 1, true))
    assert_true(filters.remove(p, a))
    assert_nil(registry.sections[a])
    assert_nil(filters.shared_quota(p, b, key))
    assert_eq({ request(b).get_slot(2).min, request(b).get_slot(3).value.quality, request(b).active, registry.sections[b].hold.active },
      { 20, 'rare', true, false })
  end)

  it('rejects every policy change on a shared pair before changing the registry, guards, order, native slots or source group', function()
    for _, spec in ipairs({
      { 'reserve', 'source', 'platforms' }, { 'reserve', 'from', { aquilo = true } }, { 'reserve', 'kind', 'transport' },
      { 'transport', 'to', { fulgora = true } }, { 'transport', 'sink', 'platforms' },
      { 'depot', 'supply', 'planet' }, { 'depot', 'proxy', true },
    }) do
      local w = enabled()
      local p = w.platform
      w.groups.Stock = { filters = { { value = { name = 'iron' }, min = 15, max = 78 } }, members = {} }
      for _, id in ipairs({ 8, 3 }) do
        assert_eq(filters.set(p, { id = id, kind = spec[1], from = { nauvis = true }, blocks = { { group = 'Stock' } } }), id)
      end
      local entry = storage.v2[p.index]
      local group, order = w.groups.Stock.filters, entry.assignment_order
      local version, serial, writes = filters.version(p), storage.v2_block_serial, w.writes
      for _, id in ipairs({ 3, 8 }) do
        local before, other = entry.filters[id], id == 3 and 8 or 3
        local source = before.blocks[1]
        local guard = filters.block_guard(source, 1)
        local snapshot, refs = source.snapshot, entry.sections[id]
        local quota = filters.shared_quota(p, id, key)
        assert_false(filters.patch(p, id, { [spec[2]] = spec[3] }))
        assert_eq(filters.notice(p, id), { item = key, other = other, reason = spec[2], tick = game.tick })
        assert_true(entry.filters[id] == before and filters.block(p, id, 1, guard) == source and source.snapshot == snapshot)
        assert_true(entry.sections[id] == refs and entry.assignment_order == order and w.groups.Stock.filters == group)
        assert_true(quota == filters.shared_quota(p, id, key))
        assert_eq({ quota.total, group[1].max, filters.version(p), storage.v2_block_serial, w.writes }, { 30, 78, version, serial, writes })
        assert_eq(before.duplicates, {})
      end
      assert_true(filters.remove(p, 8))
      assert_nil(filters.notice(p, 3))
    end
  end)

  it('rejects an edit to a group shared by incompatible assignments without changing the native group or either snapshot', function()
    local w = enabled()
    local p = w.platform
    local native = stocked_group()
    w.groups.Cargo = { members = {}, filters = { [5] = native.filters[5] } }
    local a = filters.set(p, { kind = 'reserve', source = 'platforms', blocks = { { group = 'Cargo' } } })
    local b = filters.set(p, { kind = 'depot', blocks = { { group = 'Cargo' } } })
    local snap = filters.block(p, a, 1).snapshot
    local raw, writes, version = w.groups.Cargo.filters, w.writes, filters.version(p)
    assert_false(filters.board_pick(p, a, 1, 'iron', nil, 1))
    assert_eq(filters.notice(p, a), { item = key, other = b, reason = 'kind', tick = game.tick })
    assert_false(filters.board_pick(p, b, 1, 'iron', nil, 1))
    assert_eq(filters.notice(p, b), { item = key, other = a, reason = 'kind', tick = game.tick })
    assert_true(snap == filters.block(p, a, 1).snapshot and raw == w.groups.Cargo.filters)
    assert_eq({ raw[5], raw[1], w.writes, filters.version(p) }, { native.filters[5], nil, writes, version })
    assert_true(filters.block_active(p, b, 1, false))
    assert_nil(filters.notice(p, a))
    assert_true(filters.board_pick(p, a, 1, 'iron', nil, 1))
    assert_false(filters.block_active(p, b, 1, true))
  end)

  it('includes every compatible active occurrence after an external edit, skips intermediate incompatible IDs and can promote their policy', function()
    local w = enabled()
    local p = w.platform
    w.groups.Stock = { filters = {}, members = {} }
    local b = reserve(p, 5, { { group = 'Stock' } })
    local other = filters.set(p, { kind = 'depot', id = 3, blocks = { { group = 'Stock' } } })
    local a = reserve(p, 2, { { group = 'Stock' }, block(40) })
    local c = reserve(p, 7, { block(0, 'rare') })
    w.groups.Stock.filters = { { value = { name = 'iron' }, min = 10, max = 91 } }
    assert_true(filters.refresh_group(p.force, 'Stock'))
    local entry = storage.v2[p.index]
    assert_eq(filters.shared_quota(p, b, key), { total = 60, by_id = { [a] = 50, [b] = 10 } })
    assert_eq(entry.filters[other].duplicates, { [key] = a })
    assert_nil(filters.shared_quota(p, other, key))
    assert_nil(next(entry.sections[other] or {}))
    assert_false(filters.board_pick(p, c, 1, 'iron', nil, 2))
    assert_eq(filters.notice(p, c).other, other)
    game.tick = game.tick + 1800
    assert_nil(filters.notice(p, c))
    assert_eq(entry.filters[other].duplicates, { [key] = a })
    assert_true(filters.remove(p, a))
    assert_eq(entry.filters[b].duplicates, { [key] = other })
    assert_nil(filters.shared_quota(p, b, key))
    assert_eq(entry.filters[other].items[1].min, 10)
    assert_true(filters.block_active(p, other, 1, false))
    assert_eq(entry.filters[b].duplicates, {})
    assert_eq(entry.sections[b].req_nauvis.get_slot(2).min, 10)
    assert_eq(w.groups.Stock.filters[1].max, 91)
  end)

  it('rejects a shared group edit on another hub before touching any group, section or assignment in either ID order', function()
    for _, owner in ipairs({ 2, 5 }) do
      local w = enabled()
      local src, remote = w.platform, w.other
      remote.name = 'Second hub'
      w.groups.Stock = { filters = {}, members = {} }
      local edited = filters.set(src, { id = owner, name = 'Same local ID', kind = 'reserve', blocks = { { group = 'Stock' } } })
      local receiver = reserve(remote, owner, { block(80) })
      filters.patch(remote, receiver, { name = 'Remote reserve' })
      local depot_id = owner == 2 and 5 or 2
      filters.set(remote, { id = depot_id, name = 'Remote depot', kind = 'depot', blocks = { { group = 'Stock' } } })
      local group, src_block, linked = w.groups.Stock.filters, filters.block(src, edited, 1), filters.block(remote, depot_id, 1)
      local src_snapshot, remote_snapshot = src_block.snapshot, linked.snapshot
      local request = storage.v2[remote.index].sections[receiver].req_nauvis
      local versions, writes, attempts = { filters.version(src), filters.version(remote) }, w.writes, w.attempts
      assert_false(apply.board_pick(w.player, src.index, edited, 1, 'iron', nil, 1))
      assert_true(w.groups.Stock.filters == group and next(group) == nil)
      assert_true(src_block.snapshot == src_snapshot and linked.snapshot == remote_snapshot)
      assert_true(request.valid and request == storage.v2[remote.index].sections[receiver].req_nauvis)
      assert_eq({ filters.version(src), filters.version(remote), w.writes, w.attempts, request.get_slot(2).min },
        { versions[1], versions[2], writes, attempts, 80 })
      local notice = assert(filters.notice(src, edited))
      assert_eq({ notice.other, notice.other_platform_index, notice.other_platform_name, notice.other_caption, notice.reason },
        { owner, remote.index, 'Second hub', 'Remote reserve', 'kind' })
      filters.patch(remote, receiver, { name = '' })
      remote.name = 'Renamed hub'
      notice = assert(filters.notice(src, edited))
      assert_eq({ notice.other_platform_name, notice.other_caption }, { 'Renamed hub', { 'shm-orbital-logistics.assignment-unnamed', owner } })
      assert_true(filters.block_active(remote, depot_id, 1, false))
      assert_nil(filters.notice(src, edited))
      assert_true(apply.board_pick(w.player, src.index, edited, 1, 'iron', nil, 1))
      assert_eq(request.get_slot(2).min, 80)
      assert_false(filters.block_active(remote, depot_id, 1, true))
    end
  end)

  it('a continuous series of native edits cannot overtake nine queued hubs on a second orbit', function()
    local w = enabled()
    local force = w.platform.force
    for _, name in ipairs({ 'Busy', 'Once' }) do
      w.groups[name] = { filters = { { value = { name = 'iron' }, min = 40 } }, members = {} }
    end
    for i = 1, 25 do
      local p = force.platforms[i] or w.add_platform(i)
      p.space_location = { name = i <= 16 and 'nauvis' or 'gleba' }
      reserve(p, 1, { { group = i <= 16 and 'Busy' or 'Once' } })
    end
    local function edit(group, min)
      w.groups[group].filters[1].min = min
      assert_true(filters.on_group_changed({ section = { valid = true, group = group, owner = w.platform.hub } }))
    end
    edit('Busy', 50)
    edit('Once', 70)
    for slice = 1, 6 do
      edit('Busy', 50 + slice)
      controller.slice({ tick = slice * controller.SLICE_TICKS })
      if slice == 4 then
        for i = 17, 25 do
          assert_eq(storage.v2[i].sections[1].req_nauvis.get_slot(2).min, 70, 'A once-queued hub must finish within four slices')
          assert_nil(filters.pending_group_updates()[i])
        end
      end
    end
    for _ = 1, 4 do filters.flush_group_updates() end
    assert_nil(filters.pending_group_updates())
    for i = 1, 16 do assert_eq(storage.v2[i].sections[1].req_nauvis.get_slot(2).min, 56) end
  end)

  it('checks a manual group delta only on linked hubs and shares other native group reads across those hubs', function()
    local w = enabled()
    local src = w.platform
    for _, name in ipairs({ 'Cargo', 'Copper', 'Unrelated' }) do w.groups[name] = { filters = {}, members = {} } end
    w.groups.Copper.filters[1] = { value = { name = 'copper' }, min = 15 }
    local edited = reserve(src, 2, { { group = 'Cargo' } })
    for i = 2, 4 do
      local p = src.force.platforms[i] or w.add_platform(i)
      filters.set(p, { kind = 'depot', id = 2, blocks = { { group = 'Cargo' }, { group = 'Cargo' } } })
      reserve(p, 5, { { group = 'Copper' } })
    end
    reserve(w.add_platform(6), 2, { { group = 'Unrelated' } })
    local reads, get = {}, src.force.get_logistic_group
    src.force.get_logistic_group = function(name)
      reads[name] = (reads[name] or 0) + 1
      return get(name)
    end
    assert_true(filters.board_set(src, edited, 1, { { name = 'iron', min = 12 } }))
    assert_eq({ reads.Copper, reads.Unrelated }, { 1, nil })
    for i = 2, 4 do assert_eq(filters.shared_quota(src.force.platforms[i], 2, key).total, 24) end
    w.groups.Copper.filters[2] = { value = { name = 'iron' }, min = 80 }
    assert_true(filters.on_group_changed({ section = { valid = true, group = 'Copper', owner = w.other.hub } }))
    assert_true(filters.board_min(src, edited, 1, 1, 18))
    assert_eq(storage.v2[w.other.index].filters[5].duplicates, { [key] = 2 })
  end)

  it('recreating or renaming into a recently deleted group cannot silently activate a conflicting remote link', function()
    for _, rename in ipairs({ false, true }) do
      local w = enabled()
      local src, remote = w.platform, w.other
      w.groups.Vacated = { filters = {}, members = {} }
      local source = reserve(src, 2, { block(12) })
      if rename then assert_true(filters.group_set(src, source, 1, 'Original')) end
      local held = reserve(remote, 5, { block(80) })
      local depot_id = filters.set(remote, { kind = 'depot', blocks = { { group = 'Vacated' } } })
      src.force.delete_logistic_group('Vacated')
      local writes, attempts = w.writes, w.attempts
      assert_false(filters.group_set(src, source, 1, 'Vacated', rename))
      assert_eq({ w.writes, w.attempts, w.groups.Vacated, filters.block(remote, depot_id, 1).group }, { writes, attempts, nil, 'Vacated' })
      local notice = assert(filters.notice(src, source))
      assert_eq({ notice.other_platform_index, notice.other }, { remote.index, held })
      assert_true(filters.recover(remote))
      assert_nil(filters.notice(src, source))
      assert_true(filters.group_set(src, source, 1, 'Vacated', rename))
      assert_eq(w.groups.Vacated.filters[1].min, 12)
    end
  end)

  it('backfills a map-only queue once, removes cancelled and invalid hubs, and displays the applied board until its FIFO turn', function()
    local w = enabled()
    local force = w.platform.force
    w.groups.Stock = { filters = { { value = { name = 'iron' }, min = 40 } }, members = {} }
    local old_pending = {}
    for i = 1, 14 do
      local p = force.platforms[i] or w.add_platform(i)
      reserve(p, 1, { { group = 'Stock' }, block(60) })
      old_pending[i] = p
    end
    local last = force.platforms[14]
    local linked = filters.block(last, 1, 1)
    w.groups.Stock.filters[1].min = 45
    assert_eq(filters.block_items(last, linked)[1].min, 45)
    assert_eq(filters.applied_block_items(linked)[1].min, 40)
    storage.v2_group_updates = old_pending
    w.groups.Stock.filters[1].min = 70
    assert_true(filters.remove(force.platforms[11], 1))
    force.platforms[12].valid = false
    local previously_read = linked.snapshot
    assert_eq(filters.block_items(last, linked)[1].min, 40)
    assert_true(linked.snapshot == previously_read)
    filters.flush_group_updates()
    assert_true(filters.pending_group_updates()[14] == last)
    assert_eq({ filters.applied_block_items(linked)[1].min, filters.shared_quota(last, 1, key).total }, { 40, 100 })
    filters.flush_group_updates()
    assert_nil(filters.pending_group_updates())
    assert_eq({ filters.applied_block_items(linked)[1].min, filters.shared_quota(last, 1, key).total }, { 70, 130 })
  end)

  it('keeps an edit received during a hub write at the tail and discards the obsolete group read for the rest of the slice', function()
    local w = enabled()
    local force = w.platform.force
    w.groups.Stock = { filters = { { value = { name = 'iron' }, min = 40 } }, members = {} }
    for i = 1, 10 do reserve(force.platforms[i] or w.add_platform(i), 1, { { group = 'Stock' } }) end
    local event = { section = { valid = true, group = 'Stock', owner = w.platform.hub } }
    w.groups.Stock.filters[1].min = 70
    assert_true(filters.on_group_changed(event))
    local first
    w.on_write = function(section)
      w.on_write = nil
      first = section.owner.surface.platform
      w.groups.Stock.filters[1].min = 90
      assert_true(filters.on_group_changed(event))
    end
    filters.flush_group_updates()
    assert_true(filters.pending_group_updates()[first.index] == first)
    local ready = 0
    for index in pairs(force.platforms) do
      if not filters.pending_group_updates()[index] then
        assert_eq(storage.v2[index].sections[1].req_nauvis.get_slot(2).min, 90)
        ready = ready + 1
      end
    end
    assert_eq(ready, 7)
    filters.flush_group_updates()
    assert_nil(filters.pending_group_updates())
    for index in pairs(force.platforms) do assert_eq(storage.v2[index].sections[1].req_nauvis.get_slot(2).min, 90) end
  end)

  it('rebuilds the old maximum and suppressed legacy records on first tick, preserves their sources, and never adds its physical total back', function()
    local w = enabled()
    local p = w.platform
    p.space_location = { name = 'nauvis' }
    local function old(id, min, blocks, duplicates)
      return { id = id, kind = 'reserve', source = 'planet', from = { nauvis = true }, to = {}, blocks = blocks,
        items = min and { { name = 'iron', min = min } } or {}, duplicates = duplicates or {} }
    end
    local a = old(2, 60, { block(60), block(40) })
    a.blocks[2].token, a.blocks[2].editor_position, a.blocks[1].editor_position = 72, 1, 2
    local b = old(5, nil, { block(20) }, { [key] = 2 })
    local excluded = old(7, nil, { block(99) }, { [key] = 2 })
    excluded.source = 'platforms'
    local legacy = old(9, 3)
    local empty = old(11, nil, {})
    local entry = { filters = { [2] = a, [5] = b, [7] = excluded, [9] = legacy, [11] = empty },
      assignment_order = { 7, 5, 2, 9, 11 }, sections = {}, next_id = 12 }
    storage.v2 = { [p.index] = entry }
    storage.v2_sections_cleaned = true
    filters.write(p, a)
    assert_eq(entry.sections[2].req_nauvis.get_slot(2).min, 60)
    controller.first_tick()
    local quota = { total = 123, by_id = { [2] = 100, [5] = 20, [9] = 3 } }
    assert_eq(filters.shared_quota(p, 2, key), quota)
    assert_eq(entry.sections[2].req_nauvis.get_slot(2).min, 123)
    assert_eq({ entry.filters[7].duplicates, entry.filters[5].duplicates, #entry.filters[11].blocks, entry.filters[9].blocks[1].items[1].min },
      { { [key] = 2 }, {}, 0, 3 })
    local written, version, record = w.writes, entry.version, filters.shared_quota(p, 2, key)
    controller.first_tick()
    controller.pass()
    assert_true(record == filters.shared_quota(p, 2, key))
    assert_eq({ w.writes, entry.version, entry.assignment_order, filters.block_guard(filters.block(p, 2, 2), 2) },
      { written, version, { 7, 5, 2, 9, 11 }, { group = '', token = 72 } })
    assert_eq(filters.block(p, 2, 2).editor_position, 1)
    controller.migrate()
    assert_eq({ w.writes, filters.shared_quota(p, 5, key) }, { written, quota })
    assert_eq(filters.block(p, 2, 1).items[1].min, 60)
    assert_true(filters.remove(p, 2))
    assert_eq(entry.sections[5].req_nauvis.get_slot(2).min, 23)
  end)

  it('recovers only the missing part of the local minimum when multiple group snapshots have been lost', function()
    local w = enabled()
    local p = w.platform
    for _, name in ipairs({ 'Lost first', 'Lost second' }) do
      w.groups[name] = { members = {}, filters = { { value = { name = 'iron' }, min = 20 } } }
    end
    local a = reserve(p, 2, { block(60), { group = 'Lost first' }, { group = 'Lost second' } })
    local b = reserve(p, 5, { block(35) })
    for i, name in ipairs({ 'Lost first', 'Lost second' }) do
      filters.block(p, a, i + 1).snapshot = nil
      p.force.delete_logistic_group(name)
    end
    local writes = w.writes
    assert_true(filters.recover(p))
    assert_eq(filters.shared_quota(p, b, key), { total = 135, by_id = { [a] = 100, [b] = 35 } })
    assert_eq({ filters.block(p, a, 2).items[1].min, filters.block(p, a, 3).items, w.writes },
      { 40, { { name = 'iron', quality = 'normal', pos = 1, min = 0 } }, writes })
    assert_false(filters.resync(p))
  end)

  it('limits the local and shared effective target to the largest engine minimum without altering the raw slots', function()
    local w = enabled()
    local p = w.platform
    local max = 2147483647
    local a = reserve(p, 2, { block(max - 1), block(1) })
    local b = reserve(p, 5, { block(0) })
    assert_eq(filters.shared_quota(p, b, key), { total = max, by_id = { [a] = max, [b] = 0 } })
    assert_false(filters.board_min(p, a, 2, 1, max + 1))
    assert_eq(filters.block(p, a, 2).items[1].min, 1)
    assert_true(filters.board_min(p, a, 2, 1, 10))
    assert_true(filters.board_min(p, b, 1, 1, 20))
    local entry = storage.v2[p.index]
    assert_eq(filters.shared_quota(p, b, key), { total = max, by_id = { [a] = max, [b] = 20 } })
    assert_eq({ filters.block(p, a, 2).items[1].min, entry.sections[a].req_nauvis.get_slot(2).min,
      filters.deficit(entry.filters[a], { [key] = max - 3 }, { [key] = 1 }), filters.deficit(entry.filters[b], {}, {}) }, { 10, max, 2, 0 })
  end)

  it('coalesces a broad group change by hub, reads the native filters once per slice and leaves idle slices alone', function()
    local w = enabled()
    local force = w.platform.force
    w.groups.Stock = { filters = { { value = { name = 'iron' }, min = 40 } }, members = {} }
    local versions = {}
    for i = 1, 19 do
      local p = force.platforms[i] or w.add_platform(i)
      reserve(p, 2, { block(60), { group = 'Stock' } })
      reserve(p, 5, { block(20) })
      versions[i] = filters.version(p)
    end
    local idle = w.add_platform(51)
    local idle_reads, idle_hub = 0, idle.hub
    idle.hub = nil
    setmetatable(idle, { __index = function(_, field)
      if field == 'hub' then idle_reads = idle_reads + 1 return idle_hub end
    end })
    controller.pass()
    idle_reads = 0
    local group_reads, get = 0, force.get_logistic_group
    force.get_logistic_group = function(name)
      group_reads = group_reads + 1
      return get(name)
    end
    w.groups.Stock.filters[1].min = 45
    local event = { section = { valid = true, group = 'Stock', owner = w.platform.hub } }
    assert_true(filters.on_group_changed(event))
    w.groups.Stock.filters[1].min = 50
    assert_true(filters.on_group_changed(event))
    assert_eq(group_reads, 0)
    for step, expected in ipairs({ 8, 16, 19, 19, 19, 19 }) do
      local hook = filters.changed_hook
      filters.changed_hook = controller.on_assignment_changed
      controller.slice({ tick = step * 10 })
      filters.changed_hook = hook
      local updated = 0
      for i = 1, 19 do
        local p = force.platforms[i]
        local diff = filters.version(p) - versions[i]
        assert_true(diff == 0 or diff == 1)
        updated = updated + diff
        local target = diff == 1 and 130 or 120
        assert_eq(storage.v2[i].sections[2].req_nauvis.get_slot(2).min, target)
        assert_eq(filters.shared_quota(p, 5, key).total, target)
      end
      assert_eq(updated, expected)
      assert_eq(group_reads, math.min(3, step))
      if step < controller.SLICES then assert_eq(idle_reads, 0, 'A quantity edit must not rebuild the platform portions') end
    end
    assert_nil(filters.pending_group_updates())
  end)

  it('recovers the aggregate once from request markers without inventing contributions for assignments with no physical slot', function()
    local w = enabled()
    local p = w.platform
    local a = reserve(p, 3, { block(60), block(40) })
    local b = reserve(p, 8, { block(20) })
    assert_eq(filters.shared_quota(p, b, key).total, 120)
    local writes = w.writes
    storage.v2 = {}
    controller.pass()
    local recovered = filters.list(p)
    assert_eq({ #recovered, recovered[1].id, #recovered[1].blocks, recovered[1].blocks[1].items[1].min }, { 1, a, 1, 120 })
    assert_nil(filters.shared_quota(p, a, key))
    assert_nil(filters.block(p, b, 1))
    controller.pass()
    assert_eq({ w.writes, storage.v2[p.index].sections[a].req_nauvis.get_slot(2).min }, { writes, 120 })
  end)

  it('removes an unmarked physical owner when a representable lower ID joins, then restores it only once', function()
    local w = enabled()
    local p, previous_log = w.platform, log
    log = function() end
    local high = reserve(p, 9002, { block(20) })
    local entry = storage.v2[p.index]
    local request, hold = entry.sections[high].req_nauvis, entry.sections[high].hold
    local low = reserve(p, 3, { block(100) })
    assert_eq({ request.valid, hold.valid, entry.sections[low].req_nauvis.get_slot(2).min, p.hub.get_logistic_sections().sections_count },
      { false, false, 120, 2 })
    assert_true(filters.remove(p, low))
    assert_eq({ entry.sections[high].req_nauvis.get_slot(2).min, p.hub.get_logistic_sections().sections_count }, { 20, 2 })
    assert_true(filters.remove(p, high))
    assert_eq(p.hub.get_logistic_sections().sections_count, 0)
    log = previous_log
  end)

  it('retries a partially written group update from the original blocks and unblocks the hub after the repair', function()
    local w = enabled()
    local p = w.platform
    w.groups.Stock = { filters = { { value = { name = 'iron' }, min = 40 } }, members = {} }
    local a = reserve(p, 2, { block(60), { group = 'Stock' } })
    local b = reserve(p, 5, { block(20) })
    local entry = storage.v2[p.index]
    assert_eq(entry.sections[a].req_nauvis.get_slot(2).min, 120)
    w.groups.Stock.filters[1].min = 50
    w.on_write = function() error('Interrupted hub write') end
    assert_error(function() filters.refresh_group(p.force, 'Stock') end, 'Interrupted hub write')
    w.on_write = nil
    assert_true(filters.pending_group_updates()[p.index] == p)
    assert_eq({ filters.block_items(p, filters.block(p, a, 2))[1].min, filters.shared_quota(p, b, key).total }, { 40, 120 })
    filters.flush_group_updates()
    assert_nil(filters.pending_group_updates())
    assert_eq({ entry.sections[a].req_nauvis.get_slot(2).min, filters.shared_quota(p, b, key).total,
      p.hub.get_logistic_sections().sections_count }, { 130, 130, 2 })
  end)
end)

describe('shared editor order', function()
  local function detail(platform)
    return detail_model.build(platform, { contents = {}, incoming = {} })
  end

  local function indices(rows)
    local result = {}
    for position, row in ipairs(rows) do result[position] = row.index end
    return result
  end

  local function assignment_tag(platform, id)
    return { reorder_kind = 'assignment', card = platform.index, assignment = id }
  end

  local function block_order(platform, id)
    local order = {}
    for position, block in ipairs(detail(platform).assignments[id].blocks) do
      order[position] = {
        reorder_kind = 'block', card = platform.index, assignment = id, block = block.index, block_guard = block.guard,
      }
    end
    return order
  end

  it('rejects a stale assignment list even when the second player moves only the other rows', function()
    local w = world()
    local p, peer = w.platform, { index = 2, force = w.platform.force }
    local order = {}
    for i, id in ipairs({ 19, 4, 71 }) do
      filters.set(p, { kind = 'reserve', id = id, name = 'Cargo' })
      order[i] = assignment_tag(p, id)
    end
    local source = assignment_tag(p, 19)
    assert_true(apply.reorder_matches(w.player, source, order))
    apply.assignment_patch(peer, p.index, 4, { name = 'Renamed' })
    apply.assignment_add(peer, w.other.index)
    assert_true(apply.reorder_matches(w.player, source, order))
    assert_false(apply.reorder_matches(w.player, assignment_tag(p, 5), order))
    assert_false(apply.reorder_matches(w.player, source, { order[1], assignment_tag(w.other, 4), order[3] }))
    assert_false(apply.reorder_matches({ force = { platforms = { [p.index] = p } } }, source, order))

    assert_true(apply.assignment_move(peer, p.index, 71, 4))
    assert_false(apply.reorder_matches(w.player, source, order))
    order[2], order[3] = order[3], order[2]
    assert_true(apply.reorder_matches(w.player, source, order))
    local added = apply.assignment_add(peer, p.index)
    assert_false(apply.reorder_matches(w.player, source, order))
    order[4] = assignment_tag(p, added)
    assert_true(apply.reorder_matches(w.player, source, order))
    assert_true(apply.assignment_remove(peer, p.index, 4))
    assert_false(apply.reorder_matches(w.player, source, order))
    assert_false(apply.reorder_matches(w.player, source, { order[1], order[2], order[3] }))
  end)

  it('matches physical block indices and both guard fields for the source and every row in screen order', function()
    local w = world()
    local p, peer = w.platform, { index = 2, force = w.platform.force }
    w.groups.Cargo = stocked_group()
    local id = filters.set(p, { kind = 'reserve', blocks = {
      { group = 'Cargo' }, { group = 'Cargo' }, { items = { { name = 'ore', min = 5 } } },
    } })
    local other_id = filters.add(p)
    local a, b, c = table.unpack(block_order(p, id))
    assert_true(apply.block_move(peer, p.index, id, 3, c.block_guard, 1, a.block_guard))
    local order = { c, a, b }
    assert_true(apply.reorder_matches(w.player, c, order))
    assert_false(apply.reorder_matches(w.player, c, { a, b, c }))
    local other_row = { card = p.index, reorder_kind = 'block', assignment = other_id, block = 1, block_guard = a.block_guard }
    assert_false(apply.reorder_matches(w.player, c, { c, other_row, b }))
    assert_false(apply.reorder_matches(w.player, c, { c, assignment_tag(p, id), b }))
    assert_true(apply.board_set(peer, p.index, id, 3, { { name = 'ore', min = 24 } }))
    apply.assignment_patch(peer, p.index, id, { name = 'Renamed' })
    assert_true(apply.block_add(peer, p.index, other_id))
    assert_true(apply.assignment_move(peer, p.index, other_id, id))
    assert_true(apply.reorder_matches(w.player, c, order))

    local stale = { reorder_kind = 'block', card = p.index, assignment = id, block = 1, block_guard = b.block_guard }
    assert_false(apply.reorder_matches(w.player, stale, order))
    assert_false(apply.reorder_matches(w.player, c, { c, stale, b }))
    stale.block_guard = { group = 'Cargo' }
    assert_false(apply.reorder_matches(w.player, stale, order))
    assert_true(apply.group_set(peer, p.index, id, 1, '', false))
    assert_false(apply.reorder_matches(w.player, c, order))
    order = block_order(p, id)
    assert_true(apply.reorder_matches(w.player, c, order))
    assert_true(apply.block_add(peer, p.index, id))
    assert_false(apply.reorder_matches(w.player, c, order))
    assert_true(apply.block_remove(peer, p.index, id, 2))
    assert_false(apply.reorder_matches(w.player, c, order))

    order = block_order(p, id)
    local _, records = filters.editor_assignments(p)
    apply.assignment_patch(peer, p.index, id, { blocks = filters.copy_blocks(records[id]) })
    assert_false(apply.reorder_matches(w.player, order[1], order))
  end)

  it('checks a legacy snapshot without initializing saved fields, consulting logistics or publishing a refresh', function()
    local w = world()
    local p = w.platform
    local function unexpected_read() error('Snapshot validation consulted logistics') end
    p.hub.get_logistic_sections, p.force.get_logistic_group, p.force.get_logistic_groups = unexpected_read, unexpected_read, unexpected_read
    local first, last = assignment_tag(p, 4), assignment_tag(p, 19)
    assert_false(apply.reorder_matches(w.player, first, { first }))
    assert_nil(storage.v2)
    local entry = { filters = { [19] = { id = 19 }, [4] = { id = 4, blocks = { { group = 'Cargo' }, { group = 'Cargo' } } } } }
    storage.v2 = { [p.index] = entry }
    assert_true(apply.reorder_matches(w.player, last, { first, last }))
    setmetatable(entry.filters, { __pairs = function() error('A block gesture enumerated the platform assignments') end })
    local order = {}
    for index = 1, 2 do
      order[index] = { card = p.index, assignment = 4, reorder_kind = 'block', block = index,
        block_guard = { group = 'Cargo', token = -index } }
    end
    assert_true(apply.reorder_matches(w.player, order[2], order))
    local inline = { card = p.index, assignment = 19, reorder_kind = 'block', block = 1, block_guard = { group = '', token = -1 } }
    assert_true(apply.reorder_matches(w.player, inline, { inline }))
    assert_nil(entry.filters[19].blocks)
    assert_nil(entry.assignment_order)
    assert_nil(entry.filters[4].blocks[2].token)
    assert_eq({ w.refreshes, w.reads, w.writes, w.attempts }, { {}, 0, 0, 0 })
  end)

  it('starts sparse legacy assignments in ID order, moves to the former target position and appends every new ID', function()
    local w = world()
    local p, peer = w.platform, { index = 2, force = w.platform.force }
    local guard = { group = '', token = -1 }
    assert_false(apply.assignment_move(w.player, p.index, 4, 71))
    assert_false(apply.block_move(w.player, p.index, 4, 1, guard, 2, guard))
    assert_eq(detail(p).list, {})
    assert_nil(storage.v2)
    local records = {}
    for _, id in ipairs({ 71, 4, 19 }) do
      records[id] = { id = id, name = 'Cargo', kind = 'reserve', source = 'platforms', items = {}, from = {}, to = {} }
    end
    storage.v2 = { [p.index] = { filters = records } }
    assert_eq(indices(detail(p).list), { 4, 19, 71 })
    local function cached_order()
      local sort = table.sort
      table.sort = function(values, compare)
        assert(#values < 2, 'The editor sorted an established assignment order during a snapshot')
        return sort(values, compare)
      end
      local ok, view = pcall(detail, p)
      table.sort = sort
      assert(ok, view)
      return indices(view.list)
    end
    assert_eq(cached_order(), { 4, 19, 71 })
    assert_true(apply.assignment_move(peer, p.index, 4, 71))
    assert_eq(cached_order(), { 19, 71, 4 })
    assert_true(apply.assignment_move(w.player, p.index, 4, 19))
    assert_eq(indices(detail(p).list), { 4, 19, 71 })
    assert_false(apply.assignment_move(peer, p.index, 4, 4))
    assert_false(apply.assignment_move(peer, p.index, 19, 2))
    assert_false(apply.assignment_move(peer, w.other.index, 4, 71))
    assert_eq(w.refreshes, { { 'player', p.index }, { 'player', p.index } })

    assert_true(apply.assignment_move(peer, p.index, 4, 71))
    filters.migrate()
    assert_eq(indices(detail(p).list), { 19, 71, 4 })
    local registry = filters.list(p)
    assert_eq({ registry[1].id, registry[2].id, registry[3].id }, { 4, 19, 71 })
    assert_true(apply.assignment_remove(w.player, p.index, 71))
    assert_false(apply.assignment_move(peer, p.index, 71, 4))
    assert_eq(apply.assignment_add(w.player, p.index), 72)
    filters.set(p, { id = 1, kind = 'depot' })
    filters.set(p, { id = 19, kind = 'transport', name = 'Changed' })
    local view = detail(p)
    assert_eq(indices(view.list), { 19, 4, 72, 1 })
    assert_eq({ view.assignments[19].index, view.assignments[19].name }, { 19, 'Changed' })
    assert_nil(view.assignments[71])
  end)

  it('refuses a delayed drag after every assignment was deleted and the empty platform migrated', function()
    local w = world()
    local p = w.platform
    local a, b = filters.add(p), filters.add(p)
    assert_true(filters.remove(p, a))
    assert_true(filters.remove(p, b))
    filters.migrate()
    assert_false(filters.managed(p))
    assert_nil(storage.v2[p.index])
    assert_eq(filters.next_id(w.other), 1)
    local c, d = filters.add(p), filters.add(p)
    assert_false(apply.assignment_move(w.player, p.index, a, b))
    assert_eq(indices(detail(p).list), { c, d })
    assert_eq(w.refreshes, {})
  end)

  it('guards both ends of a move between identically named legacy blocks across deletion, append and a lost link', function()
    local w = world()
    local p, peer = w.platform, { index = 2, force = w.platform.force }
    local id = 8
    w.groups.Cargo = stocked_group()
    storage.v2 = { [p.index] = { filters = { [id] = {
      id = id, name = 'Stock', kind = 'reserve', source = 'platforms', from = {}, to = {}, items = {},
      blocks = { { group = 'Cargo' }, { group = 'Cargo', active = false }, { group = 'Cargo' } },
    } } } }
    local function blocks() return detail(p).assignments[id].blocks end
    local old = blocks()
    assert_eq(indices(old), { 1, 2, 3 })
    assert_true(apply.open_amount(w.player, p.index, id, 1, 2))
    assert_true(apply.block_move(peer, p.index, id, 1, old[1].guard, 3, old[3].guard))
    local moved = blocks()
    assert_eq(indices(moved), { 2, 3, 1 })
    assert_eq({ moved[1].guard, moved[2].guard, moved[3].guard }, {
      { group = 'Cargo', token = -2 }, { group = 'Cargo', token = -3 }, { group = 'Cargo', token = -1 },
    })
    moved[2].guard = nil
    detail_model.restore_row({ blocks = moved }, p.force.name)
    assert_eq(moved[2].guard, old[3].guard)
    assert_true(confirm(w.amount, 5))
    assert_false(apply.block_move(peer, p.index, id, 1, old[1].guard, 1, old[1].guard))
    assert_false(apply.block_move(peer, p.index, id, 1, { group = 'Cargo' }, 2, old[2].guard))
    assert_false(apply.block_move(peer, p.index, id, 1, old[1].guard, 2, nil))
    assert_false(apply.block_move(peer, p.index, id, 0, old[1].guard, 2, old[2].guard))
    assert_eq(w.refreshes, { { 'player', p.index } })

    assert_true(apply.block_remove(w.player, p.index, id, 1))
    local kept = blocks()
    assert_eq(indices(kept), { 1, 2 })
    assert_eq({ kept[1].guard, kept[2].guard, kept[1].active }, { old[2].guard, old[3].guard, false })
    assert_false(confirm(w.amount, 15))
    assert_false(apply.block_move(peer, p.index, id, 1, old[1].guard, 2, kept[2].guard))
    assert_false(apply.block_move(peer, p.index, id, 1, kept[1].guard, 2, old[2].guard))
    assert_eq(#w.refreshes, 2)
    assert_true(apply.block_move(peer, p.index, id, 2, kept[2].guard, 1, kept[1].guard))
    assert_true(apply.block_add(w.player, p.index, id))
    assert_true(apply.group_set(w.player, p.index, id, 3, 'Cargo', false))
    local added = blocks()
    assert_eq(indices(added), { 2, 1, 3 })
    assert_true(added[3].guard.token > 0)
    assert_false(apply.block_move(peer, p.index, id, 3, old[3].guard, 2, kept[2].guard))

    p.force.delete_logistic_group('Cargo')
    assert_true(filters.recover(p))
    local recovered = blocks()
    assert_eq(indices(recovered), { 2, 1, 3 })
    assert_eq(recovered[1].guard, { group = '', token = -3 })
    assert_eq(recovered[1].items[1].min, 5)
    assert_false(apply.block_move(peer, p.index, id, 2, kept[2].guard, 1, recovered[2].guard))
  end)

  it('copies a moved layout independently and a replacement in storage order rejects gestures from the old rows', function()
    local w = world()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', blocks = { {}, {}, {} } })
    local old = detail(p).assignments[id].blocks
    assert_true(apply.block_move(w.player, p.index, id, 3, old[3].guard, 1, old[1].guard))
    apply.assignment_patch(w.player, p.index, id, { name = 'Moved' })
    local copy_id = filters.set(w.other, { kind = 'depot', blocks = filters.copy_blocks(filters.list(p)[1]) })
    local copied = detail(w.other).assignments[copy_id].blocks
    assert_eq(indices(copied), { 3, 1, 2 })
    assert_true(copied[1].guard.token ~= old[3].guard.token)
    assert_true(apply.block_move(w.player, w.other.index, copy_id, 3, copied[1].guard, 2, copied[3].guard))
    assert_eq(indices(detail(w.other).assignments[copy_id].blocks), { 1, 2, 3 })
    local original = detail(p).assignments[id]
    detail_model.restore_row(original, p.force.name)
    assert_eq(indices(original.blocks), { 3, 1, 2 })
    assert_eq(original.blocks[1].guard, old[3].guard)
    apply.assignment_patch(w.player, p.index, id, { blocks = { {}, {} } })
    local replaced = detail(p).assignments[id].blocks
    assert_eq(indices(replaced), { 1, 2 })
    assert_false(apply.block_move(w.player, p.index, id, 1, old[1].guard, 2, replaced[2].guard))
    assert_false(apply.block_move(w.player, p.index, id, 1, replaced[1].guard, 2, old[2].guard))
  end)

  it('moves editor rows without reading logistics, touching hub slots or changing the winning assignment or group holders', function()
    local w = enabled()
    local p = w.platform
    w.groups.Cargo = { members = {}, filters = {} }
    local id = filters.set(p, { id = 4, kind = 'reserve', source = 'planet', from = { nauvis = true }, blocks = {
      { items = { { name = 'ore', min = 12 } } }, { group = 'Cargo' }, { items = { { name = 'coal', min = 6 } } },
    } })
    local other = filters.set(p, { id = 20, kind = 'reserve', blocks = { { group = 'Cargo' } } })
    w.groups.Cargo.filters = stocked_group().filters
    assert_true(filters.refresh_group(p.force, 'Cargo'))
    local entry = storage.v2[p.index]
    local request = entry.sections[id].req_nauvis
    local blocks = detail(p).assignments[id].blocks
    local first_holder, second_holder = w.groups.Cargo.members[1], w.groups.Cargo.members[2]
    local version, writes, reads, allocations = filters.version(p), w.writes, w.reads, w.attempts
    local sections, group, names = p.hub.get_logistic_sections, p.force.get_logistic_group, p.force.get_logistic_groups
    local function unexpected_read() error('Reordering consulted hub sections or force groups') end
    p.hub.get_logistic_sections, p.force.get_logistic_group, p.force.get_logistic_groups = unexpected_read, unexpected_read, unexpected_read
    assert_true(apply.assignment_move(w.player, p.index, id, other))
    assert_true(apply.block_move(w.player, p.index, id, 1, blocks[1].guard, 3, blocks[3].guard))
    p.hub.get_logistic_sections, p.force.get_logistic_group, p.force.get_logistic_groups = sections, group, names
    assert_eq({ filters.version(p), w.writes, w.reads, w.attempts }, { version, writes, reads, allocations })
    assert_eq(w.refreshes, { { 'player', p.index }, { 'player', p.index } })
    assert_false(filters.resync(p))
    assert_eq(w.writes, writes)
    assert_true(request == entry.sections[id].req_nauvis)
    assert_eq({ request.get_slot(2).value.name, request.get_slot(2).min, request.get_slot(3).value.name,
      request.get_slot(3).min, request.get_slot(4).value.name, request.get_slot(4).min }, { 'ore', 12, 'iron', 5, 'coal', 6 })
    assert_eq(entry.filters[other].duplicates, { ['iron|rare'] = id })
    assert_eq(#w.groups.Cargo.members, 2)
    assert_true(w.groups.Cargo.members[1] == first_holder and w.groups.Cargo.members[2] == second_holder)
  end)
end)

describe('visible use count of a linked logistic group', function()
  it('counts blocks rather than distinct groups, assignments, platforms or enabled flags', function()
    local w = enabled()
    local p, other = w.platform, w.other
    local existing_surface = { valid = true, hidden = false }
    game.surfaces['shm-orbital-logistics-groups'] = existing_surface
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 15 } } })
    assert_true(filters.group_set(p, id, 1, 'SOME_DEL'))
    local group = w.groups.SOME_DEL
    local first = group.members[1]
    assert_eq({ #group.members, first.owner.name, first.owner.surface.hidden, first.active }, { 1, holders.NAME, true, false })
    assert_false(existing_surface.hidden)
    assert_true(first.owner.surface ~= existing_surface)
    assert_eq(group.filters[1].min, 15)
    assert_true(filters.block_add(p, id))
    assert_true(filters.group_set(p, id, 2, 'SOME_DEL'))
    assert_true(filters.block_active(p, id, 2, false))
    local third = filters.set(other, { kind = 'transport', blocks = { { group = 'SOME_DEL', active = false } } })
    local vanilla = other.hub.get_logistic_sections().add_section('SOME_DEL')
    vanilla.multiplier = 3
    assert_eq(#group.members, 4)
    assert_true(filters.patch(p, id, { name = 'Renamed assignment' }) == id)
    assert_true(group.members[1] == first)
    assert_true(filters.group_set(p, id, 1, ''))
    assert_eq(#group.members, 3)
    assert_true(filters.block_remove(p, id, 2))
    assert_eq(#group.members, 2)
    assert_true(filters.remove(other, third))
    assert_eq({ #group.members, vanilla.valid, vanilla.active, vanilla.multiplier, vanilla.get_slot(1).min },
      { 1, true, true, 3, 15 })
    assert_true(group.members[1] == vanilla)
  end)

  it('moves only the selected use on rebinding, and keeps both player filters and uses on whole-group rename', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', items = { { name = 'ore', min = 15 } } })
    assert_true(filters.group_set(p, id, 1, 'Stock'))
    assert_true(filters.block_add(p, id))
    assert_true(filters.group_set(p, id, 2, 'Stock'))
    local ordinary = w.other.hub.get_logistic_sections().add_section('Stock')
    assert_eq(#w.groups.Stock.members, 3)
    assert_true(filters.group_set(p, id, 2, 'Spare'))
    assert_eq({ #w.groups.Stock.members, #w.groups.Spare.members, ordinary.group }, { 2, 1, 'Stock' })
    assert_true(filters.group_set(p, id, 1, 'Renamed', true))
    assert_nil(w.groups.Stock)
    assert_eq({ #w.groups.Renamed.members, #w.groups.Spare.members, ordinary.group, ordinary.get_slot(1).min },
      { 2, 1, 'Renamed', 15 })
    assert_true(filters.group_delete(p.force, 'Spare'))
    assert_nil(w.groups.Spare)
    assert_nil(filters.block(p, id, 2).group)
    assert_eq(filters.block(p, id, 2).items[1].min, 15)
    assert_eq(#w.groups.Renamed.members, 2)
  end)

  it('backfills an existing save once, removes only owned uses while off and prunes a removed platform', function()
    local w = world()
    local p, other = w.platform, w.other
    w.groups.Cargo = stocked_group()
    local vanilla = p.hub.get_logistic_sections().add_section('Cargo')
    for _, platform in ipairs({ p, other }) do
      filters.set(platform, { kind = 'reserve', blocks = { { group = 'Cargo', active = false } } })
      storage.v2[platform.index].group_counts = nil
    end
    assert_eq(#w.groups.Cargo.members, 1)
    settings.global[filters.SETTING].value = true
    controller.first_tick()
    assert_eq(#w.groups.Cargo.members, 3)
    controller.first_tick()
    controller.pass()
    assert_eq(#w.groups.Cargo.members, 3)
    settings.global[filters.SETTING].value = false
    controller.on_setting_changed({ setting = filters.SETTING })
    assert_eq(#w.groups.Cargo.members, 1)
    assert_true(w.groups.Cargo.members[1] == vanilla)
    settings.global[filters.SETTING].value = true
    controller.on_setting_changed({ setting = filters.SETTING })
    assert_eq(#w.groups.Cargo.members, 3)
    p.force.platforms[other.index] = nil
    controller.slice({ tick = 60 })
    assert_eq(#w.groups.Cargo.members, 2)
    assert_true(vanilla.valid and vanilla.active)
  end)

  it('spills past the chest section limit and never recreates a deleted group', function()
    local w = enabled()
    local p, blocks = w.platform, {}
    p.force.create_logistic_group('Cargo')
    for i = 1, 101 do blocks[i] = { active = false, group = 'Cargo' } end
    local id = filters.set(p, { kind = 'reserve', blocks = blocks })
    local members = w.groups.Cargo.members
    assert_eq(#members, 101)
    assert_true(members[1].owner ~= members[101].owner)
    for _, member in ipairs(members) do assert_false(member.active) end
    assert_eq(p.hub.get_logistic_sections().sections_count, 0)
    members[1].owner.destroy()
    filters.apply(p)
    assert_eq(#w.groups.Cargo.members, 101)
    p.force.delete_logistic_group('Cargo')
    assert_true(filters.recover(p))
    assert_nil(w.groups.Cargo)
    assert_nil(filters.block(p, id, 101).group)
    assert_false(holders.tracks(p.index))
  end)

  it('releases old uses when the assignment registry is recovered from hub markers without block links', function()
    local w = enabled()
    local p = w.platform
    w.groups.Cargo = stocked_group()
    local vanilla = w.other.hub.get_logistic_sections().add_section('Cargo')
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', blocks = { { group = 'Cargo' } } })
    assert_eq(#w.groups.Cargo.members, 2)
    storage.v2 = {}
    controller.pass()
    assert_nil(filters.block(p, id, 1).group)
    assert_eq(#w.groups.Cargo.members, 1)
    assert_true(w.groups.Cargo.members[1] == vanilla)
  end)
end)

local function marked(section, kind, role, platform_index, id)
  local slot, wanted = section.get_slot(1), marker.filter(kind, role, platform_index, id)
  local value = slot and slot.value
  return value ~= nil and slot.min == wanted.min and value.type == 'virtual' and value.name == wanted.value.name
    and value.quality == wanted.value.quality
end

describe('service sections with a marker', function()
  it('prepares an empty-To transport lock only when its source or recipient requires pad protection and never runs it next to the local request', function()
    local w = enabled()
    local p = w.platform
    p.space_location = { name = 'nauvis' }
    local id = filters.set(p, { kind = 'transport', source = 'planet', from = { nauvis = true }, to = {},
      items = { { name = 'iron', min = 100 } } })
    local function roles()
      local sections = storage.v2[p.index].sections[id]
      local flags = {}
      for role, section in pairs(sections) do flags[role] = section.active end
      return flags
    end
    local function move(place)
      p.space_location = { name = place }
      filters.locate(p)
      filters.apply(p)
    end
    assert_eq(roles(), { req_nauvis = true })
    assert_eq(filters.patch(p, id, { source = 'platforms' }), id)
    assert_eq(roles(), { hold = true })
    move('gleba')
    assert_eq(roles(), { hold = false })
    assert_eq(filters.patch(p, id, { source = 'planet', sink = 'platforms' }), id)
    assert_eq(roles(), { hold = true, req_nauvis = false })
    move('nauvis')
    assert_eq(roles(), { hold = false, req_nauvis = true })
    assert_eq(filters.patch(p, id, { sink = 'any' }), id)
    assert_eq(roles(), { req_nauvis = true })
  end)

  it('writes the marker into slot 1 and the items behind it of an unnamed section', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true },
      items = { { name = 'ore', min = 12 }, { name = 'coal', min = 3 } } })
    local filter = filters.list(p)[1]
    local refs = storage.v2[p.index].sections[id]
    local hold, request = refs.hold.filters, refs.req_nauvis.filters
    assert_eq({ refs.hold.group, refs.req_nauvis.group }, { '', '' })
    assert_eq(w.groups, {})
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    assert_true(marked(refs.req_nauvis, 'reserve', 'req_nauvis', p.index, id))
    assert_eq({ hold[2].value.name, hold[2].min, hold[2].request_from, hold[3].value.name, hold[3].min },
      { 'ore', 0, 'all', 'coal', 0 })
    assert_eq({ request[2].value.name, request[2].min, request[2].import_from, request[2].request_from, request[3].value.name },
      { 'ore', 12, 'nauvis', 'planet', 'coal' })
    assert_eq({ hold[4], request[4], refs.hold.active, refs.req_nauvis.active }, { nil, nil, true, false })
    assert_eq(filter.items, { { name = 'ore', quality = 'normal', min = 12 }, { name = 'coal', quality = 'normal', min = 3 } })
    assert_eq(w.writes, 6)
  end)

  it('switches only the active flags between edits and writes no slot', function()
    local w = enabled()
    local p = w.platform
    filters.set(p, { kind = 'transport', source = 'planet', from = { nauvis = true }, to = { aquilo = true },
      items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[1]
    local written = w.writes
    for _, step in ipairs({ { 'nauvis', true, false }, { nil, false, true }, { 'aquilo', false, false }, { 'nauvis', true, false } }) do
      p.space_location = step[1] and { name = step[1] } or nil
      filters.locate(p)
      filters.apply(p)
      assert_eq({ refs.req_nauvis.active, refs.hold.active }, { step[2], step[3] })
    end
    assert_eq(w.writes, written)
  end)

  it('restores an erased or replaced marker slot and leaves the items behind it alone', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms',
      items = { { name = 'ore', min = 12 }, { name = 'coal', min = 3 } } })
    local refs = storage.v2[p.index].sections[id]
    local hold = refs.hold.filters
    refs.hold.clear_slot(1)
    local written = w.writes
    filters.apply(p)
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    assert_eq({ hold[2].value.name, hold[3].value.name, w.writes }, { 'ore', 'coal', written + 1 })
    refs.hold.set_slot(1, { value = { type = 'virtual', name = 'signal-lock' }, min = 7 })
    written = w.writes
    filters.apply(p)
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    assert_eq({ hold[2].value.name, hold[3].value.name, w.writes }, { 'ore', 'coal', written + 2 })
    refs.hold.set_slot(1, { value = { type = 'item', name = 'stone' }, min = 1 })
    written = w.writes
    filters.apply(p)
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    assert_eq({ hold[2].value.name, hold[3].value.name, hold[4], w.writes }, { 'ore', 'coal', nil, written + 6 })
    assert_nil(filters.list(p)[1].broken)
  end)

  it('restores a section the player removed within one pass and switches it on in the same pass', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'transport', source = 'planet', from = { nauvis = true }, to = { aquilo = true },
      items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local filter = filters.list(p)[1]
    p.space_location = { name = 'aquilo' }
    filters.locate(p)
    filters.apply(p)
    p.hub.get_logistic_sections().remove_section(entry.sections[id].hold.index)
    local written = w.writes
    filters.apply(p)
    local restored = entry.sections[id].hold
    assert_eq({ restored.valid, restored.group, restored.active, w.writes }, { true, '', false, written + 2 })
    assert_true(marked(restored, 'transport', 'hold', p.index, id))
    p.hub.get_logistic_sections().remove_section(restored.index)
    filters.apply(p)
    local rewritten = entry.sections[id].hold
    assert_eq({ rewritten.valid, rewritten.group, rewritten.active, w.writes }, { true, '', false, written + 4 })
    assert_true(marked(rewritten, 'transport', 'hold', p.index, id))
    assert_eq(rewritten.filters[2].value.name, 'ore')
    assert_eq(filters.list(p)[1], filter)
    assert_nil(filter.broken)
    assert_eq(w.groups, {})
  end)

  it('leaves the role of a hub full of sections broken and tries again once the hub changes', function()
    local w = enabled()
    local p = w.platform
    w.full = true
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local filter = filters.list(p)[1]
    assert_eq(filter.broken, { hold = true })
    local attempts = w.attempts
    filters.apply(p)
    filters.apply(p)
    assert_eq(w.attempts, attempts)
    w.full = false
    local sections = p.hub.get_logistic_sections()
    local player = sections.add_section('Player')
    filters.apply(p)
    assert_eq({ sections.sections_count, player.index, sections[2].group, filter.broken },
      { 2, 1, '', nil })
    assert_eq(storage.v2[p.index].sections[id].hold, sections[2])
    assert_eq({ #filters.sorted_names(w.groups), w.groups.Player ~= nil }, { 1, true })
  end)

  it('drops a marked section without a registry record and all but the lowest of two marked copies', function()
    local w = enabled()
    local p = w.platform
    filters.set(p, { id = 1, kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    filters.set(p, { id = 2, kind = 'reserve', source = 'platforms', items = { { name = 'coal', min = 3 } } })
    local entry = storage.v2[p.index]
    local kept, orphan = entry.sections[1].hold, entry.sections[2].hold
    local sections = p.hub.get_logistic_sections()
    local copy = sections.add_section()
    copy.set_slot(1, kept.get_slot(1))
    copy.set_slot(2, kept.get_slot(2))
    local player = sections.add_section('Player')
    entry.filters[2] = nil
    assert_eq({ kept.index, orphan.index, copy.index, player.index }, { 1, 2, 3, 4 })
    filters.apply(p)
    assert_eq({ kept.valid, copy.valid, orphan.valid, player.valid }, { true, false, false, true })
    assert_eq({ sections.sections_count, entry.sections[1].hold == kept, player.index }, { 2, true, 2 })
    assert_eq({ #filters.sorted_names(w.groups), w.groups.Player ~= nil, kept.filters[2].value.name }, { 1, true, 'ore' })
  end)

  it('strips a foreign marker from an unnamed section of a managed hub and leaves named members alone', function()
    local w = enabled()
    local p = w.platform
    filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local sections = p.hub.get_logistic_sections()
    local plain = sections.add_section()
    plain.set_slot(1, marker.filter('reserve', 'hold', w.other.index, 9))
    plain.set_slot(2, { value = { type = 'item', name = 'stone' }, min = 5 })
    local foreign = marker.filter('reserve', 'hold', w.other.index, 9)
    local member = sections.add_section(seed.group_name(w.other.index, { id = 9, kind = 'reserve', name = 'Far' }, 'hold'))
    member.set_slot(1, foreign)
    filters.apply(p)
    assert_eq({ plain.valid, plain.group, plain.get_slot(1), plain.get_slot(2).value.name }, { true, '', nil, 'stone' })
    assert_eq({ member.valid, member.get_slot(1) == foreign }, { true, true })
    assert_eq(sections.sections_count, 3)
  end)

  it('unlinks its marked section again from a group of the player and writes the slots of the assignment anew', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    local hold = refs.hold
    w.groups.Mine = { filters = { [1] = { value = { type = 'item', name = 'stone' }, min = 5 } }, members = {} }
    hold.group = 'Mine'
    assert_eq({ hold.get_slot(1), hold.get_slot(2), #w.groups.Mine.members }, { w.groups.Mine.filters[1], nil, 1 })
    local written = w.writes
    filters.apply(p)
    assert_eq({ refs.hold == hold, hold.group, hold.valid, hold.active, #w.groups.Mine.members },
      { true, '', true, true, 0 })
    assert_true(marked(hold, 'reserve', 'hold', p.index, id))
    assert_eq({ hold.filters[2].value.name, hold.filters[3], w.writes }, { 'ore', nil, written + 3 })
    assert_eq(w.groups.Mine.filters[1].value.name, 'stone')
  end)

  it('re-marks its own section from a slot event on slot 1 and ignores the writes of the mod itself', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    refs.hold.clear_slot(1)
    assert_true(filters.on_slot_changed({ section = refs.hold, slot_index = 1 }))
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    assert_eq(storage.v2[p.index].dirty, true)
    refs.hold.set_slot(2, { value = { type = 'item', name = 'coal' }, min = 0 })
    assert_false(filters.on_slot_changed({ section = refs.hold, slot_index = 2 }))
    assert_eq(refs.hold.get_slot(2).value.name, 'coal')
    local seen = {}
    w.on_write = function()
      local handled = filters.on_slot_changed({ section = refs.hold, slot_index = 1 })
      seen[#seen + 1] = handled
    end
    refs.hold.clear_slot(1)
    w.on_write = nil
    assert_eq(seen, { false, true })
    filters.apply(p)
    assert_eq({ marked(refs.hold, 'reserve', 'hold', p.index, id), storage.v2[p.index].dirty, refs.hold.get_slot(2).value.name },
      { true, nil, 'coal' })
    assert_false(filters.on_slot_changed({ section = { valid = true, owner = { valid = true, type = 'cargo-landing-pad' } }, slot_index = 1 }))
    assert_false(filters.on_slot_changed({ section = { valid = true, owner = { valid = false } }, slot_index = 1 }))
  end)

  it('re-marks a section in place when the kind of its assignment changes and leaves its items alone', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    local hold, request = refs.hold, refs.req_nauvis
    local written = w.writes
    apply.assignment_patch(w.player, p.index, id, { kind = 'depot', supply = 'platform' })
    local after = storage.v2[p.index].sections[id]
    assert_eq({ after.hold == hold, after.req_nauvis == request }, { true, true })
    assert_eq({ hold.group, request.group }, { '', '' })
    assert_true(marked(hold, 'depot', 'hold', p.index, id))
    assert_true(marked(request, 'depot', 'req_nauvis', p.index, id))
    assert_eq({ hold.filters[2].value.name, request.filters[2].min, w.writes, w.attempts }, { 'ore', 12, written + 4, 2 })
  end)

  it('leaves the slots and the hub alone when the assignment is renamed', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    local hold, request = refs.hold, refs.req_nauvis
    local written, attempts = w.writes, w.attempts
    apply.assignment_patch(w.player, p.index, id, { name = 'Renamed' })
    local after = storage.v2[p.index].sections[id]
    assert_eq({ after.hold == hold, after.req_nauvis == request }, { true, true })
    assert_eq({ hold.group, request.group, w.writes, w.attempts }, { '', '', written, attempts })
    assert_eq({ filters.list(p)[1].name, p.hub.get_logistic_sections().sections_count, w.groups }, { 'Renamed', 2, {} })
  end)

  it('unlinks a managed section that still carries a service name and its marker at the first pass, without writing a slot', function()
    local w = enabled()
    local p = w.platform
    local name = seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'hold')
    local section = p.hub.get_logistic_sections().add_section(name)
    section.set_slot(1, marker.filter('reserve', 'hold', p.index, 4))
    section.set_slot(2, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 0, request_from = 'all' })
    section.active = false
    local ore = { name = 'ore', quality = 'normal', min = 12 }
    storage.v2 = { [p.index] = { next_id = 5, sections = {}, applied_location = false, filters = { [4] = {
      id = 4, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { ore }, duplicates = {}, blocks = { { active = true, items = { ore }, token = 1 } },
    } } } }
    local written = w.writes
    filters.apply(p)
    assert_eq({ storage.v2[p.index].sections[4].hold == section, section.group, section.active, w.writes },
      { true, '', true, written })
    assert_eq({ w.groups[name], section.filters[2].value.name }, { nil, 'ore' })
    apply.assignment_patch(w.player, p.index, 4, { name = 'Renamed' })
    assert_eq({ section.valid, section.group, section.active, w.writes }, { true, '', true, written })
    assert_eq({ section.filters[1].value.type, section.filters[2].value.name, w.groups }, { 'virtual', 'ore', {} })
    assert_eq({ filters.list(p)[1].name, storage.v2[p.index].sections[4].hold == section }, { 'Renamed', true })
  end)

  it('unlinks a service section of the old scheme before the marker is written, so a foreign member of its group keeps the filters', function()
    local w = enabled()
    local p = w.platform
    local name = seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'hold')
    local section = p.hub.get_logistic_sections().add_section(name)
    section.set_slot(1, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 0, request_from = 'all' })
    local foreign = w.other.hub.get_logistic_sections().add_section(name)
    local ore = { name = 'ore', quality = 'normal', min = 12 }
    storage.v2 = { [p.index] = { next_id = 5, sections = {}, applied_location = false, filters = { [4] = {
      id = 4, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { ore }, duplicates = {}, blocks = { { active = true, items = { ore }, token = 1 } },
    } } } }
    filters.apply(p)
    assert_eq({ section.group, marked(section, 'reserve', 'hold', p.index, 4), section.filters[2].value.name }, { '', true, 'ore' })
    assert_eq({ foreign.group, foreign.get_slot(1).value.type, foreign.get_slot(1).value.name, foreign.get_slot(2), foreign.valid },
      { name, 'item', 'ore', nil, true })
    assert_true(w.groups[name] ~= nil)
  end)

  it('unlinks and rewrites the named sections of the registry at the migration after a version change', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local name = seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'hold')
    local section = p.hub.get_logistic_sections().add_section(name)
    section.set_slot(1, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 0, request_from = 'all' })
    local ore = { name = 'ore', quality = 'normal', min = 12 }
    storage.v2 = { [p.index] = { next_id = 5, sections = {}, applied_location = false, filters = { [4] = {
      id = 4, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { ore }, duplicates = {}, blocks = { { active = true, items = { ore }, token = 1 } },
    } } } }
    controller.migrate()
    assert_eq({ section.valid, section.group, marked(section, 'reserve', 'hold', p.index, 4), section.filters[2].value.name,
      section.filters[2].min, w.groups[name], filters.list(p)[1].broken }, { true, '', true, 'ore', 0, nil, nil })
    assert_eq(storage.v2[p.index].sections[4].hold == section, true)
    assert_eq(lines, { 'Orbital Logistics: section cleanup at the migration: platforms=2, sections unlinked=1, '
      .. 'sections removed=0, groups deleted=1, names left=0, failed=0' })
    log = nil
  end)

  it('puts the marker in front of the items of an unmarked service section once, after unlinking it', function()
    local w = enabled()
    local p = w.platform
    local name = seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'hold')
    local section = p.hub.get_logistic_sections().add_section(name)
    section.set_slot(1, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 0, request_from = 'all' })
    section.active = false
    local ore = { name = 'ore', quality = 'normal', min = 12 }
    storage.v2 = { [p.index] = { next_id = 5, sections = {}, applied_location = false, filters = { [4] = {
      id = 4, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { ore }, duplicates = {}, blocks = { { active = true, items = { ore }, token = 1 } },
    } } } }
    local written = w.writes
    filters.apply(p)
    local refs = storage.v2[p.index].sections[4]
    assert_eq({ refs.hold == section, section.group, section.active, w.writes }, { true, '', true, written + 3 })
    assert_true(marked(section, 'reserve', 'hold', p.index, 4))
    assert_eq({ section.filters[2].value.name, section.filters[2].min, section.filters[2].request_from }, { 'ore', 0, 'all' })
    filters.apply(p)
    assert_eq({ w.writes, section.group, w.groups[name] }, { written + 3, '', nil })
  end)

  it('repairs a section that lost its marker to a bulk write even when the hub is read first', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local hold = entry.sections[id].hold
    hold.filters = { { value = { type = 'item', name = 'ore' }, min = 0, request_from = 'all' } }
    entry.dirty = true
    filters.apply(p)
    assert_eq({ entry.sections[id].hold == hold, marked(hold, 'reserve', 'hold', p.index, id), p.hub.get_logistic_sections().sections_count },
      { true, true, 1 })
    assert_eq({ hold.filters[2].value.name, hold.filters[2].request_from }, { 'ore', 'all' })
  end)

  it('leaves a section the player moved into a group of their own to the player when only a stale reference knows it', function()
    local w = enabled()
    local p = w.platform
    w.groups.Mine = { filters = {}, members = {} }
    local stale = p.hub.get_logistic_sections().add_section('Mine')
    stale.set_slot(1, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 0, request_from = 'all' })
    local ore = { name = 'ore', quality = 'normal', min = 12 }
    storage.v2 = { [p.index] = { next_id = 5, applied_location = false, dirty = true,
      sections = { [4] = { hold = stale } },
      filters = { [4] = {
        id = 4, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
        supply = 'platform', items = { ore }, duplicates = {}, blocks = { { active = true, items = { ore }, token = 1 } },
      } } } }
    filters.apply(p)
    local hold = storage.v2[p.index].sections[4].hold
    assert_eq({ hold == stale, hold.group, marked(hold, 'reserve', 'hold', p.index, 4) }, { false, '', true })
    assert_eq({ stale.group, stale.get_slot(1).value.name, stale.valid }, { 'Mine', 'ore', true })
  end)

  it('leaves the section without a marker, broken and with one warning when the assignment number does not fit', function()
    local w = enabled()
    local p = w.platform
    local warnings = {}
    log = function(text) warnings[#warnings + 1] = text end
    local id = filters.set(p, { id = 9000, kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    local slots = refs.hold.filters
    assert_eq({ slots[1], slots[2].value.name, refs.hold.active, filters.list(p)[1].broken }, { nil, 'ore', true, { hold = true } })
    filters.apply(p)
    filters.apply(p)
    assert_eq(#warnings, 1)
    assert_true(warnings[1]:find('assignment number 9000 does not fit', 1, true) ~= nil)
    p.hub.get_logistic_sections().add_section('Player')
    filters.apply(p)
    assert_eq({ p.hub.get_logistic_sections().sections_count, #warnings, storage.v2[p.index].sections[id].hold == refs.hold },
      { 2, 1, true })
    log = nil
  end)

  it('rediscovers the assignments behind the markers when the registry is lost and reads the hubs only once', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { name = 'Lost name', kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local refs = storage.v2[p.index].sections[id]
    assert_true(marked(refs.hold, 'reserve', 'hold', p.index, id))
    storage.v2[p.index] = nil
    filters.migrate()
    local filter = filters.list(p)[1]
    assert_eq({ filter.kind, filter.name, filter.source, filter.supply, filter.from, filters.next_id(p) },
      { 'reserve', '', 'planet', 'platform', { nauvis = true }, id + 1 })
    assert_eq(filter.items, { { name = 'ore', quality = 'normal', min = 12 } })
    assert_eq(storage.v2[p.index].sections, {})
    local written, reads = w.writes, w.reads
    filters.migrate()
    filters.migrate()
    assert_eq(w.reads, reads)
    local entry = storage.v2[p.index]
    filters.apply(p)
    assert_eq({ entry.sections[id].hold == refs.hold, entry.sections[id].req_nauvis == refs.req_nauvis, w.writes },
      { true, true, written })
  end)

  it('returns an assignment that only holds cargo with zero minimums when the registry is lost', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { name = 'Stock', kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    assert_eq(filters.sorted_names(storage.v2[p.index].sections[id]), { 'hold' })
    storage.v2[p.index] = nil
    filters.migrate()
    local filter = filters.list(p)[1]
    assert_eq({ filter.id, filter.kind, filter.name, filter.source, filter.supply, filter.from },
      { id, 'reserve', '', 'platforms', 'planet', {} })
    assert_eq(filter.items, { { name = 'ore', quality = 'normal', min = 0 } })
    assert_eq(filters.sorted_names(filters.compiled(filter)), { 'hold' })
  end)

  it('drops a marked section of a platform whose registry is present instead of restoring a record', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local orphan = p.hub.get_logistic_sections().add_section()
    orphan.set_slot(1, marker.filter('reserve', 'hold', p.index, id + 5))
    local reads = w.reads
    filters.migrate()
    assert_eq({ #filters.list(p), w.reads }, { 1, reads })
    filters.apply(p)
    assert_eq({ orphan.valid, filters.list(p)[1].id }, { false, id })
  end)

  it('recreates a request section whose import planet was changed in the hub without a slot event by the next pass', function()
    local w = enabled()
    local p = w.platform
    local warnings = {}
    log = function(text) warnings[#warnings + 1] = text end
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local request = entry.sections[id].req_nauvis
    local slot = request.get_slot(2)
    request.set_slot(2, { value = slot.value, min = slot.min, request_from = 'planet', import_from = 'fulgora' })
    local written = w.writes
    filters.apply(p)
    assert_eq({ request.valid, filters.list(p)[1].broken, entry.dirty, w.writes, #warnings }, { true, nil, true, written, 1 })
    assert_true(warnings[1]:find('request section replaced: platform ' .. p.index .. ', assignment ' .. id
      .. ', section req_nauvis: the import planet of the section was changed in the hub', 1, true) ~= nil)
    filters.apply(p)
    local restored = entry.sections[id].req_nauvis
    assert_eq({ request.valid, restored.valid, restored.filters[2].import_from, filters.list(p)[1].broken, entry.dirty, #warnings },
      { false, true, 'nauvis', nil, nil, 1 })
    log = nil
  end)

  it('keeps the request of the target planet and writes the edited request anew when slot 2 names another planet of the assignment', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true, fulgora = true }, items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local hold, target = entry.sections[id].hold, entry.sections[id].req_nauvis
    local sections = p.hub.get_logistic_sections()
    local touched = {}
    local warnings = {}
    log = function(text) warnings[#warnings + 1] = text end
    w.on_write = function(member) touched[member] = true end
    local function edit(section, bulk)
      local slot = section.get_slot(2)
      local moved = { value = slot.value, min = slot.min, request_from = 'planet', import_from = 'nauvis' }
      touched[section], touched[hold], touched[target] = nil, nil, nil
      if bulk then
        section.filters = { section.get_slot(1), moved }
      else
        section.set_slot(2, moved)
        assert_false(filters.on_slot_changed({ section = section, slot_index = 2 }))
      end
    end
    local function distinct(refs)
      local seen, number = {}, 0
      for _, section in pairs(refs) do
        if not seen[section] then
          seen[section] = true
          number = number + 1
        end
      end
      return number
    end
    local function settled(replaced)
      local after = entry.sections[id]
      return { replaced.valid, after.req_fulgora ~= replaced, after.req_fulgora.filters[2].import_from, after.req_fulgora.filters[2].min,
        after.req_nauvis == target, target.filters[2].import_from, after.hold == hold, touched[target], distinct(after),
        filters.list(p)[1].broken, entry.dirty, sections.sections_count }
    end
    local healthy = { false, true, 'fulgora', 12, true, 'nauvis', true, nil, 3, nil, nil, 3 }
    assert_eq({ hold.index, entry.sections[id].req_fulgora.index, target.index }, { 1, 2, 3 })
    local edited = entry.sections[id].req_fulgora
    edit(edited)
    filters.apply(p)
    assert_eq(settled(edited), healthy)
    assert_eq({ target.index, entry.sections[id].req_fulgora.index }, { 2, 3 })
    edited = entry.sections[id].req_fulgora
    edit(edited)
    filters.apply(p)
    assert_eq(settled(edited), healthy)
    edited = entry.sections[id].req_fulgora
    edit(edited, true)
    filters.apply(p)
    assert_eq({ edited.valid, entry.sections[id].req_fulgora == edited, entry.dirty, filters.list(p)[1].broken, #warnings },
      { true, true, true, nil, 1 })
    filters.apply(p)
    assert_eq(settled(edited), healthy)
    log = nil
  end)

  it('gives every request role its own section again when a save holds one section for two request roles', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true, fulgora = true }, items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local refs = entry.sections[id]
    local hold, edited, target = refs.hold, refs.req_fulgora, refs.req_nauvis
    local slot = edited.get_slot(2)
    edited.set_slot(2, { value = slot.value, min = slot.min, request_from = 'planet', import_from = 'nauvis' })
    entry.sections[id] = { hold = hold, req_fulgora = edited, req_nauvis = edited }
    entry.unmarked = { [id .. '/req_fulgora'] = true }
    entry.dirty = true
    filters.apply(p)
    local after = entry.sections[id]
    assert_eq({ edited.valid, after.req_fulgora ~= edited, after.req_fulgora.filters[2].import_from, after.req_nauvis == target, target.valid,
      after.hold == hold, filters.list(p)[1].broken, entry.unmarked, entry.dirty },
      { false, true, 'fulgora', true, true, true, nil, nil, nil })
    local shared = after.req_fulgora
    p.hub.get_logistic_sections().remove_section(target.index)
    entry.sections[id] = { hold = hold, req_fulgora = shared, req_nauvis = shared }
    entry.dirty = true
    filters.apply(p)
    after = entry.sections[id]
    assert_eq({ shared.valid, after.req_fulgora ~= shared, after.req_fulgora ~= after.req_nauvis, after.req_fulgora.filters[2].import_from,
      after.req_nauvis.filters[2].import_from, after.hold == hold, filters.list(p)[1].broken, entry.dirty },
      { false, true, true, 'fulgora', 'nauvis', true, nil, nil })
  end)

  it('keeps the section the registry holds for a role over a copy of its marker that stands earlier in the hub', function()
    local w = enabled()
    local p = w.platform
    filters.set(p, { id = 2, kind = 'reserve', source = 'platforms', items = { { name = 'coal', min = 3 } } })
    filters.set(p, { id = 1, kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local kept = entry.sections[1].hold
    local sections = p.hub.get_logistic_sections()
    local copy = sections.get_section(1)
    copy.filters = { kept.get_slot(1), kept.get_slot(2) }
    entry.filters[2], entry.sections[2], entry.dirty = nil, nil, true
    assert_eq({ copy.index, kept.index }, { 1, 2 })
    filters.apply(p)
    assert_eq({ copy.valid, kept.valid, sections.sections_count, entry.sections[1].hold == kept, kept.filters[2].value.name },
      { false, true, 1, true, 'ore' })
  end)

  it('removes the sections of an assignment and of a dropped role by their marker, also the copy in a group of the player', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local entry = storage.v2[p.index]
    local hold, request = entry.sections[id].hold, entry.sections[id].req_nauvis
    local copy = p.hub.get_logistic_sections().add_section()
    copy.set_slot(1, request.get_slot(1))
    copy.set_slot(2, request.get_slot(2))
    copy.group = 'Mine'
    assert_true(marked(copy, 'reserve', 'req_nauvis', p.index, id))
    apply.assignment_patch(w.player, p.index, id, { source = 'platforms' })
    assert_eq({ request.valid, copy.valid, hold.valid, #w.groups.Mine.members }, { false, false, true, 0 })
    assert_true(w.groups.Mine ~= nil)
    apply.assignment_remove(w.player, p.index, id)
    assert_eq({ hold.valid, p.hub.get_logistic_sections().sections_count, #filters.list(p) }, { false, 0, 0 })
  end)
end)

local COPIED = { { name = 'coal', quality = 'normal', min = 20, pos = 1 }, { name = 'iron', quality = 'rare', min = 5, pos = 3 } }
local MERGED = { { name = 'coal', quality = 'normal', min = 20 }, { name = 'iron', quality = 'rare', min = 5 } }

local function linked(blocks, name)
  local w = enabled()
  name = name or 'Base'
  w.groups[name] = { members = {}, filters = {
    [3] = { value = { type = 'item', name = 'iron', quality = 'rare', comparator = '=' }, min = 5 },
    [1] = { value = { type = 'item', name = 'coal', quality = 'normal', comparator = '=' }, min = 20 },
  } }
  local id = filters.set(w.platform, { kind = 'reserve', source = 'platforms', blocks = blocks or { { group = name } } })
  return w, w.platform, id
end

local function block_of(p, id)
  local block = filters.block(p, id, 1)
  return { block.group, block.active, block.snapshot, block.items }
end

local function block_view(p, id)
  local block = detail_model.build(p, { location = nil, contents = {}, incoming = {} }).assignments[id].blocks[1]
  return { block.group, block.active, block.missing, block.items }
end

describe('a linked group lost outside the window of the mod', function()
  it('keeps the last read copy of the items with their positions through edits of the assignment and reads of the group', function()
    local w, p, id = linked()
    assert_eq(block_of(p, id), { 'Base', true, COPIED, nil })
    assert_eq(filters.list(p)[1].items, MERGED)
    apply.assignment_patch(w.player, p.index, id, { name = 'Renamed' })
    assert_eq(block_of(p, id), { 'Base', true, COPIED, nil })
    w.groups.Base.filters[1].min = 25
    assert_true(filters.on_group_changed({ section = { valid = true, group = 'Base', owner = p.hub } }))
    assert_eq({ filters.block(p, id, 1).snapshot[1].min, filters.list(p)[1].items[1].min }, { 25, 25 })
    local copy = filters.copy_blocks(filters.list(p)[1])
    copy[1].snapshot[1].min = 99
    assert_eq({ copy[1].items, filters.block(p, id, 1).snapshot[1].min }, { nil, 25 })
  end)

  it('becomes an inline block with the same items, positions and flag by the next circle, without a written slot, and tells the window once', function()
    local w, p, id = linked({ { group = 'Base' }, { items = { { name = 'ore', min = 3 } } } })
    local filter = filters.list(p)[1]
    local hold = storage.v2[p.index].sections[id].hold
    local written, told = w.writes, {}
    filters.recovered_hook = function(platform) told[#told + 1] = platform.index end
    p.force.delete_logistic_group('Base')
    local before = { block_of(p, id), block_view(p, id) }
    controller.slice({ tick = 60 })
    local told_once = { told[1], told[2] }
    controller.slice({ tick = 120 })
    filters.recovered_hook = nil
    assert_eq(before, { { 'Base', true, COPIED, nil }, { 'Base', true, true, {} } })
    assert_eq({ told_once, told }, { { 1 }, { 1 } })
    assert_eq(block_of(p, id), { nil, true, nil, COPIED })
    assert_eq(block_view(p, id), { nil, true, false, COPIED })
    assert_true(filters.list(p)[1] == filter)
    assert_eq(filter.items, { { name = 'coal', quality = 'normal', min = 20 }, { name = 'iron', quality = 'rare', min = 5 }, { name = 'ore', quality = 'normal', min = 3 } })
    assert_eq({ hold.valid, hold == storage.v2[p.index].sections[id].hold, hold.filters[3].value.name, hold.filters[3].min, w.writes - written },
      { true, true, 'iron', 0, 0 })
    assert_eq(p.hub.get_logistic_sections().sections_count, 1)
  end)

  it('keeps the flag of a switched-off linked block and its items out of the assignment', function()
    local w, p, id = linked({ { group = 'Base', active = false }, { items = { { name = 'ore', min = 3 } } } })
    local filter = filters.list(p)[1]
    p.force.delete_logistic_group('Base')
    controller.slice({ tick = 60 })
    assert_eq(block_of(p, id), { nil, false, nil, COPIED })
    assert_eq(block_view(p, id), { nil, false, false, COPIED })
    assert_eq(filter.items, { { name = 'ore', quality = 'normal', min = 3 } })
    assert_eq(filters.sorted_names(storage.v2[p.index].sections[id]), { 'hold' })
  end)

  it('recovers the old local minimum once without counting a surviving inline block twice', function()
    local w = enabled()
    local p = w.platform
    local iron, coal = { name = 'iron', quality = 'normal', min = 10 }, { name = 'coal', quality = 'normal', min = 3 }
    storage.v2 = { [p.index] = { next_id = 2, sections = {}, applied_location = false, filters = { [1] = {
      id = 1, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { iron, coal }, duplicates = {},
      blocks = { { active = true, group = 'Gone', token = 1 }, { active = true, items = { { name = 'coal', quality = 'normal', min = 3, pos = 1 } }, token = 2 } },
    } } } }
    assert_nil(storage.v2[p.index].links)
    controller.slice({ tick = 60 })
    assert_eq(block_of(p, 1), { nil, true, nil,
      { { name = 'iron', quality = 'normal', min = 10, pos = 1 }, { name = 'coal', quality = 'normal', min = 0, pos = 2 } } })
    assert_eq(filters.list(p)[1].items, { iron, coal })
    assert_eq(filters.block(p, 1, 2).items, { { name = 'coal', quality = 'normal', min = 3, pos = 1 } })
    assert_eq(storage.v2[p.index].links, 0)
  end)

  it('leaves a switched-off block without a copy empty: the merge of the assignment is only for a switched-on block', function()
    local w = enabled()
    local p = w.platform
    local ore = { name = 'ore', quality = 'normal', min = 3 }
    storage.v2 = { [p.index] = { next_id = 2, sections = {}, applied_location = false, filters = { [1] = {
      id = 1, name = 'Old', kind = 'reserve', from = {}, to = {}, source = 'platforms', sink = 'any', proxy = false,
      supply = 'platform', items = { ore }, duplicates = {},
      blocks = { { active = false, group = 'Gone', token = 1 }, { active = true, items = { { name = 'ore', quality = 'normal', min = 3, pos = 1 } }, token = 2 } },
    } } } }
    controller.slice({ tick = 60 })
    local block = filters.block(p, 1, 1)
    assert_eq({ block.group, block.active, block.snapshot, block.items, #block.items }, { nil, false, nil, {}, 0 })
    assert_eq(block_view(p, 1), { nil, false, false, {} })
    assert_eq(filters.list(p)[1].items, { ore })
  end)

  it('does not follow a group renamed in a vanilla window and leaves the renamed group alone', function()
    local w, p, id = linked()
    p.force.create_logistic_group('Renamed')
    w.groups.Renamed.filters = w.groups.Base.filters
    p.force.delete_logistic_group('Base')
    controller.slice({ tick = 60 })
    assert_eq(block_of(p, id), { nil, true, nil, COPIED })
    assert_eq({ w.groups.Renamed.filters[1].min, filters.list(p)[1].items }, { 20, MERGED })
  end)

  it('recovers the lost block before an edit resolves the assignment, so its items never drop and no section is written', function()
    local w, p, id = linked()
    local hold, written = storage.v2[p.index].sections[id].hold, w.writes
    p.force.delete_logistic_group('Base')
    apply.assignment_patch(w.player, p.index, id, { name = 'Renamed' })
    assert_eq({ block_of(p, id), filters.list(p)[1].name, filters.list(p)[1].items }, { { nil, true, nil, COPIED }, 'Renamed', MERGED })
    assert_eq({ hold.valid, hold == storage.v2[p.index].sections[id].hold, hold.filters[3].value.name, w.writes - written },
      { true, true, 'iron', 0 })
    local other = filters.add(w.other)
    assert_true(apply.group_set(w.player, w.other.index, other, 1, 'Renamed', false))
    p.force.delete_logistic_group('Renamed')
    assert_true(apply.assignment_remove(w.player, w.other.index, other))
    assert_eq(w.attempts, 2)
    assert_true(w.groups.Renamed == nil)
  end)

  it('recovers lost groups before the migration rewrites the registry', function()
    local w, p, id = linked()
    local hold, written = storage.v2[p.index].sections[id].hold, w.writes
    log = function() end
    p.force.delete_logistic_group('Base')
    controller.migrate()
    assert_eq({ block_of(p, id), hold.valid, hold == storage.v2[p.index].sections[id].hold, w.writes - written },
      { { nil, true, nil, COPIED }, true, true, 0 })
    assert_eq(filters.list(p)[1].items, MERGED)
    log = nil
  end)

  it('releases a lost link through the pencil with the copy of the items before any circle has run', function()
    local w, p, id = linked()
    p.force.delete_logistic_group('Base')
    assert_true(apply.group_set(w.player, p.index, id, 1, '', false))
    assert_eq(block_of(p, id), { nil, true, nil, COPIED })
    assert_eq(filters.list(p)[1].items, MERGED)
  end)

  it('recovers at once when the player closes an entity, controller or logistic window and refreshes the watched row', function()
    local w, p, id = linked()
    local name = 'Second'
    w.groups[name] = { members = {}, filters = { [2] = { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 7 } } }
    local second = filters.set(w.other, { kind = 'reserve', source = 'platforms', blocks = { { group = name } } })
    settings.startup, script = {}, { active_mods = {} }
    defines = { gui_type = { entity = 'entity', controller = 'controller', logistic = 'logistic', custom = 'custom' } }
    game.connected_players = {}
    local model = require('src.gui.model')
    model.attach({ state = { instances = {} }, refresh = function() end, window_open = function() return false end,
      store = { set = function() return false end } }, { version = 2, forces = {}, players = {}, catalogs = {} })
    filters.recovered_hook = require('src.gui.engine').groups_recovered
    local closed = require('src.gui.events.on_gui_closed').handle
    local refreshed = {}
    local refresh = model.refresh_watched
    model.refresh_watched = function(force_name, index) refreshed[#refreshed + 1] = force_name .. ':' .. tostring(index) end
    p.force.delete_logistic_group('Base')
    closed({ player_index = 1, gui_type = 'custom' })
    local after_custom = { block_of(p, id)[1], refreshed[1] }
    closed({ player_index = 1, gui_type = 'entity' })
    local after_entity = { block_of(p, id), refreshed[1] }
    p.force.delete_logistic_group(name)
    closed({ player_index = 1, gui_type = 'controller' })
    local after_controller = { block_of(w.other, second), refreshed[1], refreshed[2] }
    closed({ player_index = 1, gui_type = 'logistic' })
    closed({ player_index = 1, gui_type = 'entity' })
    local after_idle = { refreshed[1], refreshed[2], refreshed[3] }
    model.refresh_watched, filters.recovered_hook = refresh, nil
    model.attach(nil, nil)
    script, defines, game.connected_players = nil, nil, nil
    assert_eq(after_custom, { 'Base', nil })
    assert_eq(after_entity, { { nil, true, nil, COPIED }, 'player:1' })
    assert_eq(after_controller, { { nil, true, nil, { { name = 'ore', quality = 'normal', min = 7, pos = 2 } } }, 'player:1', 'player:2' })
    assert_eq(after_idle, { 'player:1', 'player:2', nil })
  end)

  it('restores the window of the mod before it recovers lost groups, so a failing recovery cannot cancel the restore', function()
    local w = enabled()
    settings.startup, script = {}, { active_mods = {} }
    defines = { gui_type = { entity = 'entity', controller = 'controller', logistic = 'logistic', custom = 'custom' } }
    local engine_api = require('src.gui.engine')
    local closed = require('src.gui.events.on_gui_closed').handle
    local calls = {}
    local saved = { engine_api.window_location_saved, engine_api.window_set_props, engine_api.window_location_restore, engine_api.window_args }
    local recover = filters.recover_force
    engine_api.window_location_saved = function(key) calls[#calls + 1] = 'saved ' .. key; return true end
    engine_api.window_set_props = function() calls[#calls + 1] = 'props' end
    engine_api.window_args = function() return { props = {} } end
    engine_api.window_location_restore = function(key) calls[#calls + 1] = 'restored ' .. key end
    filters.recover_force = function(force)
      calls[#calls + 1] = 'recovered ' .. force.name
      error('recovery refused')
    end
    local ok, message = pcall(closed, { player_index = 1, gui_type = 'entity' })
    local order = { calls[1], calls[2], calls[3], calls[4], calls[5] }
    engine_api.window_location_saved, engine_api.window_set_props = saved[1], saved[2]
    engine_api.window_location_restore, engine_api.window_args = saved[3], saved[4]
    filters.recover_force = recover
    script, defines = nil, nil
    assert_false(ok)
    assert_true(tostring(message):find('recovery refused', 1, true) ~= nil)
    assert_eq(order, { 'saved shm_ol_modal1', 'props', 'restored shm_ol_modal1', 'recovered player' })
  end)

  it('reads the names of the force groups once per circle and per force, and only for a force with a linked block', function()
    local w = enabled()
    local p = w.platform
    w.groups.Base = { members = {}, filters = { [1] = { value = { type = 'item', name = 'ore' }, min = 7 } } }
    local reads = 0
    local get = p.force.get_logistic_groups
    p.force.get_logistic_groups = function()
      reads = reads + 1
      return get()
    end
    filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local before = reads
    controller.slice({ tick = 60 })
    controller.slice({ tick = 70 })
    assert_eq(reads, before)
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', blocks = { { group = 'Base' } } })
    filters.set(w.other, { kind = 'reserve', source = 'platforms', blocks = { { group = 'Base' } } })
    local links = { storage.v2[p.index].links, storage.v2[w.other.index].links }
    reads = 0
    controller.slice({ tick = 120 })
    controller.slice({ tick = 130 })
    local per_circle = reads
    apply.assignment_patch(w.player, p.index, id, { name = 'Renamed' })
    local per_edit = reads
    p.force.delete_logistic_group('Base')
    controller.slice({ tick = 180 })
    apply.assignment_remove(w.player, w.other.index, 1)
    assert_eq({ links, per_circle, per_edit, storage.v2[p.index].links, storage.v2[w.other.index].links }, { { 1, 1 }, 1, 2, 0, 0 })
  end)
end)

local function former(w, p, spec)
  local id = spec.id or 1
  local filter = { id = id, name = 'Old', kind = spec.kind, from = spec.from or {}, to = spec.to or {},
    source = spec.source or 'platforms', sink = 'any', proxy = false, supply = 'platform',
    items = spec.items, duplicates = {}, blocks = { { active = true, items = spec.items, token = id } } }
  storage.v2 = storage.v2 or {}
  local entry = storage.v2[p.index] or { next_id = 1, sections = {}, applied_location = false, filters = {} }
  entry.filters[id], entry.next_id = filter, math.max(entry.next_id, id + 1)
  storage.v2[p.index] = entry
  local refs = {}
  for role, part in pairs(filters.compile(filter, PLANETS)) do
    local section = p.hub.get_logistic_sections().add_section(seed.group_name(p.index, filter, role))
    for index, slot in ipairs(part.slots) do
      section.set_slot(index, { value = { type = 'item', name = slot.name, quality = slot.quality, comparator = '=' },
        min = slot.min, request_from = role == filters.HOLD and 'all' or 'planet', import_from = slot.import_from })
    end
    refs[role] = section
  end
  entry.sections[id] = refs
  return filter, refs
end

local function named(section)
  return section.group
end

describe('one-time cleanup of named service sections', function()
  it('unlinks the named sections of the registry in place, puts the marker in front of the items and keeps the active flags', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local _, refs = former(w, p, { kind = 'reserve', source = 'planet', from = { nauvis = true },
      items = { { name = 'ore', quality = 'normal', min = 12 }, { name = 'coal', quality = 'normal', min = 3 } } })
    local hold, request = refs.hold, refs.req_nauvis
    hold.active, request.active = false, true
    local written = w.writes
    local count = section_cleanup.run()
    assert_eq({ count.platforms, count.unlinked, count.removed, count.groups, count.failed }, { 2, 2, 0, 2, 0 })
    assert_eq({ hold.group, request.group, hold.active, request.active }, { '', '', false, true })
    assert_true(marked(hold, 'reserve', 'hold', p.index, 1))
    assert_true(marked(request, 'reserve', 'req_nauvis', p.index, 1))
    assert_eq({ hold.filters[2].value.name, hold.filters[2].min, hold.filters[3].value.name, request.filters[2].min,
      request.filters[3].min, request.filters[2].import_from, request.filters[2].request_from },
      { 'ore', 0, 'coal', 12, 3, 'nauvis', 'planet' })
    assert_eq(storage.v2[p.index].sections[1], { hold = hold, req_nauvis = request })
    assert_eq({ w.groups, section_cleanup.pending() }, { {}, false })
    assert_eq(lines, { 'Orbital Logistics: section cleanup on request: platforms=2, sections unlinked=2, '
      .. 'sections removed=0, groups deleted=2, names left=0, failed=0' })
    local again = section_cleanup.run()
    assert_eq({ again.unlinked, again.removed, again.groups, again.failed, w.writes - written, #lines }, { 0, 0, 0, 0, 10, 1 })
    log = nil
  end)

  it('leaves the slots of a named section that already carries its marker and only unlinks it', function()
    local w = enabled()
    local p = w.platform
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local hold = refs.hold
    hold.set_slot(2, hold.get_slot(1))
    hold.clear_slot(1)
    hold.set_slot(1, marker.filter('reserve', 'hold', p.index, 1))
    local written = w.writes
    log = function() end
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed, w.writes - written }, { 1, 0, 1, 0, 0 })
    assert_eq({ hold.group, marked(hold, 'reserve', 'hold', p.index, 1), hold.filters[2].value.name, w.groups },
      { '', true, 'ore', {} })
    assert_eq(storage.v2[p.index].sections[1].hold == hold, true)
    log = nil
  end)

  it('deletes a service group without a section and leaves a nameless section without a marker alone', function()
    local w = enabled()
    local p = w.platform
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local sections = p.hub.get_logistic_sections()
    sections.remove_section(refs.hold.index)
    local lost = sections.add_section()
    lost.set_slot(1, { value = { type = 'item', name = 'stone', quality = 'normal', comparator = '=' }, min = 5 })
    log = function() end
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed }, { 0, 0, 1, 0 })
    assert_eq({ lost.valid, lost.group, lost.get_slot(1).value.name, lost.get_slot(1).min, marker.read(lost) == nil, w.groups },
      { true, '', 'stone', 5, true, {} })
    log = nil
  end)

  it('deletes a service group with a foreign member and leaves the foreign section nameless with its filters and without the marker', function()
    local w = enabled()
    local p = w.platform
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local hold = refs.hold
    hold.set_slot(2, hold.get_slot(1))
    hold.clear_slot(1)
    hold.set_slot(1, marker.filter('reserve', 'hold', p.index, 1))
    local name = named(hold)
    local copy = w.other.hub.get_logistic_sections().add_section(name)
    copy.active = false
    log = function() end
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed }, { 1, 0, 1, 0 })
    assert_eq({ hold.group, marked(hold, 'reserve', 'hold', p.index, 1), hold.filters[2].value.name }, { '', true, 'ore' })
    assert_eq({ copy.valid, copy.group, copy.get_slot(1) == nil, copy.get_slot(2).value.name, copy.get_slot(2).min, copy.active },
      { true, '', true, 'ore', 0, false })
    assert_eq({ name ~= '', w.groups[name] == nil }, { true, true })
    log = nil
  end)

  it('removes a named section with a role outside the plan and one without a registry record', function()
    local w = enabled()
    local p = w.platform
    local filter, refs = former(w, p, { kind = 'transport', source = 'planet', from = { nauvis = true }, to = {},
      items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local sections = p.hub.get_logistic_sections()
    local stray = {}
    for _, role in ipairs({ 'hold', 'lock', 'pull', 'req' }) do
      stray[role] = sections.add_section(seed.group_name(p.index, filter, role))
      stray[role].set_slot(1, { value = { type = 'item', name = 'ore', quality = 'normal', comparator = '=' }, min = 1 })
    end
    log = function() end
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed }, { 1, 4, 5, 0 })
    assert_eq({ refs.req_nauvis.valid, refs.req_nauvis.group, marked(refs.req_nauvis, 'transport', 'req_nauvis', p.index, 1) },
      { true, '', true })
    for _, role in ipairs({ 'hold', 'lock', 'pull', 'req' }) do
      assert_eq(stray[role].valid, false, role)
    end
    assert_eq(w.groups, {})
    local _, gone = former(w, p, { id = 2, kind = 'reserve', source = 'platforms', items = { { name = 'coal', quality = 'normal', min = 3 } } })
    local orphan = gone.hold
    storage.v2[p.index].filters[2] = nil
    local later = section_cleanup.run()
    assert_eq({ later.unlinked, later.removed, later.groups, later.failed, orphan.valid, sections.sections_count },
      { 0, 1, 1, 0, false, 1 })
    assert_eq(storage.v2[p.index].sections[2], {})
    log = nil
  end)

  it('keeps a renamed group, the groups and sections of the player, and a name that only starts with the service prefix', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local _, refs = former(w, p, { kind = 'reserve', source = 'planet', from = { nauvis = true },
      items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local sections = p.hub.get_logistic_sections()
    refs.hold.group = 'Player renamed'
    w.groups.Mine = { filters = {}, members = {} }
    local mine = sections.add_section('Mine')
    mine.set_slot(1, { value = { type = 'item', name = 'stone', quality = 'normal', comparator = '=' }, min = 5 })
    local plain = sections.add_section()
    plain.set_slot(1, { value = { type = 'item', name = 'coal', quality = 'normal', comparator = '=' }, min = 3 })
    local odd_name = filters.PREFIX .. 'leftover'
    local odd = sections.add_section(odd_name)
    odd.set_slot(1, { value = { type = 'item', name = 'wood', quality = 'normal', comparator = '=' }, min = 2 })
    odd.active = false
    local written = w.writes
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.left, count.failed, w.writes - written }, { 1, 0, 2, 1, 0, 3 })
    assert_eq({ refs.hold.group, refs.hold.get_slot(1).value.name, refs.hold.get_slot(1).min, marker.read(refs.hold) == nil },
      { 'Player renamed', 'ore', 0, true })
    assert_eq({ refs.req_nauvis.group, marked(refs.req_nauvis, 'reserve', 'req_nauvis', p.index, 1) }, { '', true })
    assert_eq({ mine.group, mine.get_slot(1).value.name, plain.group, plain.get_slot(1).value.name, sections.sections_count },
      { 'Mine', 'stone', '', 'coal', 5 })
    assert_eq({ odd.group, odd.active, odd.get_slot(1).value.name, odd.get_slot(1).min, #w.groups[odd_name].members },
      { odd_name, false, 'wood', 2, 1 })
    assert_eq(filters.sorted_names(w.groups), { 'Mine', 'Player renamed', odd_name })
    assert_eq(lines, {
      'Orbital Logistics: section cleanup: the name "' .. odd_name
        .. '" carries the service prefix but does not parse: its sections and group are left alone',
      'Orbital Logistics: section cleanup on request: platforms=2, sections unlinked=1, sections removed=0, groups deleted=2, '
        .. 'names left=1, failed=0',
    })
    log = nil
  end)

  it('leaves the sections and the group of a service name that does not parse alone, foreign members included', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local leftover = filters.PREFIX .. 'leftover'
    local own = p.hub.get_logistic_sections().add_section(leftover)
    own.set_slot(1, { value = { type = 'item', name = 'stone', quality = 'normal', comparator = '=' }, min = 4 })
    local foreign = w.other.hub.get_logistic_sections().add_section(leftover)
    foreign.active = false
    local unknown = seed.group_name(p.index, { id = 9, kind = 'unknown', name = 'x' }, 'req')
    local kind = p.hub.get_logistic_sections().add_section(unknown)
    local written = w.writes
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.left, count.failed, section_cleanup.pending() },
      { 0, 0, 0, 2, 0, false })
    assert_eq({ own.group, own.get_slot(1).value.name, foreign.group, foreign.get_slot(1).value.name, foreign.active, kind.group,
      #w.groups[leftover].members, w.groups[unknown] ~= nil, w.writes - written },
      { leftover, 'stone', leftover, 'stone', false, unknown, 2, true, 0 })
    assert_eq(lines, {
      'Orbital Logistics: section cleanup: the name "' .. leftover
        .. '" carries the service prefix but does not parse: its sections and group are left alone',
      'Orbital Logistics: section cleanup: the name "' .. unknown
        .. '" carries the service prefix but does not parse: its sections and group are left alone',
      'Orbital Logistics: section cleanup on request: platforms=2, sections unlinked=0, sections removed=0, groups deleted=0, '
        .. 'names left=2, failed=0',
    })
    log = nil
  end)

  it('strip_marker clears slot 1 only where it decodes as a marker of the mod', function()
    local w = enabled()
    local plain = w.platform.hub.get_logistic_sections().add_section()
    filters.strip_marker(plain)
    assert_eq(plain.get_slot(1), nil)
    for _, slot in ipairs({
      { value = { type = 'item', name = 'stone', quality = 'normal', comparator = '=' }, min = 5 },
      { value = { type = 'virtual', name = 'signal-0' }, min = 0 },
      { value = { type = 'virtual', name = 'signal-0', quality = 'normal' }, min = 12345 },
      { value = { type = 'virtual', name = 'signal-lock', quality = 'normal' }, min = 0 },
      { value = { type = 'virtual', name = 'signal-unlock', quality = 'normal' }, min = 2 ^ 29 },
    }) do
      plain.set_slot(1, slot)
      local written = w.writes
      filters.strip_marker(plain)
      assert_eq({ plain.get_slot(1).value.name, plain.get_slot(1).min, w.writes - written },
        { slot.value.name, slot.min, 0 }, slot.value.name)
    end
    plain.set_slot(1, marker.filter('transport', 'hold', 3, 4))
    local written = w.writes
    filters.strip_marker(plain)
    assert_eq({ plain.get_slot(1) == nil, w.writes - written }, { true, 1 })
    local name = seed.group_name(w.platform.index, { id = 4, kind = 'reserve', name = 'Old' }, 'hold')
    local member = w.other.hub.get_logistic_sections().add_section(name)
    member.set_slot(1, { value = { type = 'item', name = 'coal', quality = 'normal', comparator = '=' }, min = 7 })
    written = w.writes
    filters.dismiss_group(w.other.hub.force, name)
    assert_eq({ member.valid, member.group, member.get_slot(1).value.name, member.get_slot(1).min, w.writes - written,
      w.groups[name] == nil }, { true, '', 'coal', 7, 0, true })
  end)

  it('drops a section that the registry holds for two roles instead of rewriting it, and both roles get their own', function()
    local w = enabled()
    local p = w.platform
    log = function() end
    local _, refs = former(w, p, { kind = 'reserve', source = 'planet', from = { nauvis = true, fulgora = true },
      items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local shared = refs.req_fulgora
    p.hub.get_logistic_sections().remove_section(refs.req_nauvis.index)
    refs.req_nauvis = shared
    local written = w.writes
    local count = section_cleanup.run()
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed, w.writes - written }, { 1, 1, 3, 0, 3 })
    assert_eq({ shared.valid, refs.req_fulgora, refs.req_nauvis }, { false, nil, nil })
    filters.apply(p)
    local after = storage.v2[p.index].sections[1]
    assert_eq({ after.hold == refs.hold, after.req_fulgora ~= after.req_nauvis,
      marked(after.req_fulgora, 'reserve', 'req_fulgora', p.index, 1), marked(after.req_nauvis, 'reserve', 'req_nauvis', p.index, 1) },
      { true, true, true, true })
    log = nil
  end)

  it('runs with the setting switched off: the first tick keeps the unlinked sections in place, the migration releases the hub', function()
    local w = world()
    local p = w.platform
    log = function() end
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    refs.hold.active = false
    controller.first_tick()
    assert_eq({ refs.hold.group, refs.hold.active, marked(refs.hold, 'reserve', 'hold', p.index, 1), w.groups },
      { '', false, true, {} })
    assert_eq(controller.first_tick(), nil)
    local again = world()
    local _, released = former(again, again.platform, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    controller.migrate()
    assert_eq({ released.hold.valid, again.groups, filters.list(again.platform)[1].items[1].min,
      again.platform.hub.providing_to_other_platforms, section_cleanup.pending() }, { false, {}, 12, false, false })
    log = nil
  end)

  it('removes a section whose marker does not fit and lets the migration write the assignment a new section', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local _, refs = former(w, p, { id = 9000, kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local old = refs.hold
    controller.migrate()
    local fresh = storage.v2[p.index].sections[9000].hold
    assert_eq({ old.valid, fresh.valid, fresh ~= old, fresh.group, fresh.filters[1] == nil, fresh.filters[2].value.name,
      marker.read(fresh) == nil, filters.list(p)[1].broken }, { false, true, true, '', true, 'ore', true, { hold = true } })
    assert_true(lines[1]:find('Orbital Logistics: section cleanup failed: platform 1, assignment 9000, section hold: removed, '
      .. 'the assignment gets a new section: assignment number 9000 does not fit the section marker', 1, true) ~= nil)
    log = nil
  end)

  it('removes a section whose conversion failed, names the cause and lets the next pass write a new section', function()
    local w = enabled()
    local p = w.platform
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    w.on_write = function() error('slot write refused') end
    local old = refs.hold
    local count = section_cleanup.run()
    w.on_write = nil
    assert_eq({ count.unlinked, count.removed, count.groups, count.failed, section_cleanup.pending() }, { 0, 1, 1, 0, false })
    assert_eq({ old.valid, next(storage.v2[p.index].sections[1]) == nil }, { false, true })
    assert_true(lines[1]:find('Orbital Logistics: section cleanup failed: platform 1, assignment 1, section hold: removed, '
      .. 'the assignment gets a new section: ', 1, true) ~= nil)
    assert_true(lines[1]:find(': slot write refused', 1, true) ~= nil)
    filters.apply(p)
    local fresh = storage.v2[p.index].sections[1].hold
    assert_eq({ fresh.valid, marked(fresh, 'reserve', 'hold', p.index, 1), fresh.filters[2].value.name }, { true, true, 'ore' })
    log = nil
  end)

  it('stops at a hub that fails, cleans the other hubs, keeps the flag and finishes on the first tick', function()
    local w = enabled()
    local p = w.platform
    p.hub.unit_number, w.other.hub.unit_number = 11, 12
    local lines = {}
    log = function(text) lines[#lines + 1] = text end
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local _, far = former(w, w.other, { kind = 'reserve', source = 'platforms', items = { { name = 'coal', quality = 'normal', min = 3 } } })
    local name = named(refs.hold)
    local reclaim = filters.reclaim
    filters.reclaim = function(hub, ...)
      if hub == p.hub then error('hub refused') end
      return reclaim(hub, ...)
    end
    local count = section_cleanup.run()
    filters.reclaim = reclaim
    assert_eq({ count.platforms, count.unlinked, count.removed, count.groups, count.failed }, { 2, 1, 0, 1, 1 })
    assert_eq({ refs.hold.group, far.hold.group, marked(far.hold, 'reserve', 'hold', w.other.index, 1), section_cleanup.pending() },
      { name, '', true, true })
    assert_eq({ w.groups[name] ~= nil, w.groups[named(far.hold)] == nil }, { true, true })
    assert_eq(#lines, 2)
    assert_true(lines[1]:find('Orbital Logistics: section cleanup failed: platform 1: ', 1, true) ~= nil)
    assert_true(lines[1]:find(': hub refused', 1, true) ~= nil)
    assert_true(lines[2]:find('at the first tick', 1, true) == nil)
    assert_true(lines[2]:find('sections unlinked=1, sections removed=0, groups deleted=1, names left=0, failed=1', 1, true) ~= nil)
    local retry = controller.first_tick()
    assert_eq({ retry.unlinked, retry.removed, retry.groups, retry.failed, refs.hold.group, marked(refs.hold, 'reserve', 'hold', p.index, 1),
      section_cleanup.pending(), w.groups }, { 1, 0, 1, 0, '', true, false, {} })
    assert_true(lines[#lines]:find('Orbital Logistics: section cleanup at the first tick: platforms=2, sections unlinked=1, '
      .. 'sections removed=0, groups deleted=1, names left=0, failed=0', 1, true) ~= nil)
    assert_eq(controller.first_tick(), nil)
    log = nil
  end)

  it('a failure after an earlier success makes the save wait for a retry again', function()
    local w = enabled()
    local p = w.platform
    p.hub.unit_number = 11
    log = function() end
    section_cleanup.run()
    assert_eq(section_cleanup.pending(), false)
    local _, refs = former(w, p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local reclaim = filters.reclaim
    filters.reclaim = function() error('hub refused') end
    local count = section_cleanup.run()
    filters.reclaim = reclaim
    assert_eq({ count.failed, refs.hold.group ~= '', section_cleanup.pending() }, { 1, true, true })
    assert_eq({ section_cleanup.first_tick().failed, refs.hold.group, section_cleanup.pending() }, { 0, '', false })
    log = nil
  end)

  it('keeps the service groups of a hub that failed until the retry on the first tick', function()
    local w = enabled()
    local p = w.platform
    p.hub.unit_number = 11
    log = function() end
    local _, refs = former(w, p, { kind = 'reserve', source = 'planet', from = { nauvis = true },
      items = { { name = 'ore', quality = 'normal', min = 12 } } })
    local name = named(refs.hold)
    local copy = w.other.hub.get_logistic_sections().add_section(name)
    p.hub.get_logistic_sections().remove_section(refs.req_nauvis.index)
    local reclaim = filters.reclaim
    filters.reclaim = function(hub, ...)
      if hub == p.hub then error('hub refused') end
      return reclaim(hub, ...)
    end
    local count = section_cleanup.run('at the migration')
    filters.reclaim = reclaim
    assert_eq({ count.groups, count.failed, copy.group, w.groups[name] ~= nil, w.groups[named(refs.req_nauvis)] == nil },
      { 1, 1, name, true, true })
    local retry = section_cleanup.first_tick()
    assert_eq({ retry.groups, retry.failed, copy.group, copy.get_slot(1).value.name, w.groups, section_cleanup.pending() },
      { 1, 0, '', 'ore', {}, false })
    log = nil
  end)

  it('strips the marker from the foreign members of service groups when the mod is switched off', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local hold = storage.v2[p.index].sections[id].hold
    local name = seed.group_name(p.index, filters.list(p)[1], 'hold')
    hold.group = name
    local copy = w.other.hub.get_logistic_sections().add_section(name)
    log = function() end
    controller.release_all()
    assert_eq({ hold.valid, copy.valid, copy.group, copy.get_slot(1) == nil, copy.get_slot(2).value.name, copy.get_slot(2).min,
      w.groups[name] == nil }, { false, true, '', true, 'ore', 0, true })
    log = nil
  end)

  it('switching the mod off deletes only the groups recognized as service and keeps the names that do not parse', function()
    local w = enabled()
    local p = w.platform
    log = function() end
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local leftover = filters.PREFIX .. 'leftover'
    local own = p.hub.get_logistic_sections().add_section(leftover)
    own.set_slot(1, { value = { type = 'item', name = 'stone', quality = 'normal', comparator = '=' }, min = 5 })
    for _, name in ipairs({
      '⚙ Orbital Logistics — auto #3', '⚙ Orbital Logistics — depot #1',
      seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'lock'),
      seed.group_name(p.index, { id = 4, kind = 'reserve', name = 'Old' }, 'move'),
      'Player',
    }) do
      w.groups[name] = { filters = {}, members = {} }
    end
    local written = w.writes
    controller.release_all()
    assert_eq(filters.sorted_names(w.groups), { 'Player', leftover })
    assert_eq({ own.valid, own.group, own.get_slot(1).value.name, w.writes - written },
      { true, leftover, 'stone', 0 })
    assert_eq({ p.hub.get_logistic_sections().sections_count, storage.v2[p.index].sections[id],
      p.hub.providing_to_other_platforms }, { 1, nil, true })
    log = nil
  end)

  it('keeps the group of a service name that does not parse when the mod takes its own section out of it', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 12 } } })
    local hold = storage.v2[p.index].sections[id].hold
    local leftover = filters.PREFIX .. 'leftover'
    hold.group = leftover
    filters.apply(p)
    local group = w.groups[leftover]
    assert_eq({ hold.group, marked(hold, 'reserve', 'hold', p.index, id), group and #group.members or 'gone' },
      { '', true, 0 })
  end)

  it('an edit of an assignment no longer reads the hub sections for the former scheme roles', function()
    local w = enabled()
    local p = w.platform
    local id = filters.set(p, { kind = 'reserve', source = 'planet', from = { nauvis = true }, items = { { name = 'ore', min = 12 } } })
    local reads = w.reads
    apply.assignment_patch(w.player, p.index, id, { name = 'Renamed' })
    apply.assignment_patch(w.player, p.index, id, { blocks = { { active = true, items = { { name = 'ore', min = 15 } } } } })
    assert_eq({ w.reads - reads, p.hub.get_logistic_sections().sections_count }, { 0, 2 })
    apply.assignment_patch(w.player, p.index, id, { source = 'platforms' })
    assert_eq({ w.reads - reads, p.hub.get_logistic_sections().sections_count, filters.sorted_names(filters.compiled(filters.list(p)[1])) },
      { 2, 1, { 'hold' } })
  end)
end)

apply.refresh_force, apply.mount_amount, apply.mount_group, apply.unmount_amount = nil, nil, nil, nil
apply.find_element = nil
storage, settings, game, prototypes, log = nil, nil, nil, nil, nil
