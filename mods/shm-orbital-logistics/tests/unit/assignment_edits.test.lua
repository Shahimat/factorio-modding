local filters = require('prototypes.filters')
local marker = require('prototypes.marker')
local vanilla_groups = require('prototypes.vanilla_groups')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')
local section_cleanup = require('prototypes.section_cleanup')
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
  for index = 1, 2 do
    local sections = { sections_count = 0 }
    local hub = { valid = true, type = 'space-platform-hub', force = force, providing_to_other_platforms = false }
    hub.get_logistic_sections = function() return sections end
    sections.get_section = function(i)
      w.reads = w.reads + 1
      return sections[i]
    end
    sections.add_section = function(name)
      w.attempts = w.attempts + 1
      if w.full then return nil end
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
    force.platforms[index] = { index = index, force = force, hub = hub, valid = true, scheduled_for_deletion = 0 }
    hub.surface = { platform = force.platforms[index] }
  end
  w.platform, w.other, w.player = force.platforms[1], force.platforms[2], { index = 1, force = force }
  storage = {}
  settings = { global = { [filters.SETTING] = { value = false } } }
  game = { tick = 72, forces = { force }, get_player = function() return w.player end }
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
    local earlier = filters.set(p, { id = 2, kind = 'reserve' })
    local later = filters.set(p, { id = 5, kind = 'reserve', items = { { name = 'iron', min = 12 } } })
    local version = filters.version(p)
    assert_false(apply.board_pick(w.player, p.index, earlier, 1, 'iron', nil, 1))
    assert_nil(w.amount)
    assert_eq(filters.notice(p, earlier), { item = 'iron|normal', other = later, tick = 72 })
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
    apply.assignment_patch(w.player, p.index, earlier, { blocks = { { group = 'Cargo' } } })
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

local function marked(section, kind, role, platform_index, id)
  local slot, wanted = section.get_slot(1), marker.filter(kind, role, platform_index, id)
  local value = slot and slot.value
  return value ~= nil and slot.min == wanted.min and value.type == 'virtual' and value.name == wanted.value.name
    and value.quality == wanted.value.quality
end

describe('service sections with a marker', function()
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
