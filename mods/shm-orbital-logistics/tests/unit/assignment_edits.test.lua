local filters = require('prototypes.filters')
local vanilla_groups = require('prototypes.vanilla_groups')
local apply = require('src.gui.modal.shared.apply')
local controller = require('prototypes.controller')

local function world()
  local force = { name = 'player', platforms = {} }
  local groups = {}
  local w = { groups = groups, refreshes = {}, attempts = 0, closed = 0 }
  force.get_logistic_group = function(name) return groups[name] end
  force.get_logistic_groups = function() return filters.sorted_names(groups) end
  force.create_logistic_group = function(name) groups[name] = { filters = {}, members = {} } end
  force.delete_logistic_group = function(name) groups[name] = nil end
  for index = 1, 2 do
    local sections = { sections_count = 0 }
    local hub = { valid = true, force = force, providing_to_other_platforms = false }
    hub.get_logistic_sections = function() return sections end
    sections.get_section = function(i) return sections[i] end
    sections.add_section = function(name)
      w.attempts = w.attempts + 1
      if w.full then return nil end
      local group = groups[name] or { filters = {}, members = {} }
      groups[name] = group
      local member = { group = name, owner = hub, valid = true, is_manual = true, active = true, index = sections.sections_count + 1 }
      member.set_slot = function(i, slot) group.filters[i] = slot end
      member.clear_slot = function(i) group.filters[i] = nil end
      setmetatable(member, {
        __index = function(_, key)
          if key == 'filters' then return group.filters end
          if key == 'filters_count' then return #group.filters end
        end,
        __newindex = function(self, key, value)
          if key ~= 'filters' then rawset(self, key, value) return end
          if w.fail_write then
            w.fail_write = false
            group.filters = {}
            error('Filter write failed')
          end
          if w.ignore_write then return end
          group.filters = value
        end,
      })
      sections.sections_count = member.index
      sections[member.index] = member
      table.insert(group.members, member)
      return member
    end
    sections.remove_section = function(i)
      local member = table.remove(sections, i)
      member.valid = false
      sections.sections_count = sections.sections_count - 1
      for pos = i, sections.sections_count do sections[pos].index = pos end
      local members = groups[member.group].members
      for n, other in ipairs(members) do
        if other == member then table.remove(members, n) break end
      end
    end
    force.platforms[index] = { index = index, force = force, hub = hub, valid = true, scheduled_for_deletion = 0 }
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
    local service = filters.group_name(w.platform.index, {id = id, kind = 'reserve'}, filters.HOLD)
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

  it('external preemption removes obsolete service sections and removing the owner restores the displaced assignment', function()
    local w = world()
    local p = w.platform
    settings.global[filters.SETTING].value = true
    filters.set(p, { id = 2, kind = 'reserve', source = 'platforms' })
    filters.set(p, { id = 5, kind = 'reserve', source = 'platforms', items = { { name = 'ore', min = 15 } } })
    local assignments = filters.list(p)
    local earlier = filters.group_name(p.index, assignments[1], filters.HOLD)
    local later = filters.group_name(p.index, assignments[2], filters.HOLD)
    assert_nil(w.groups[earlier])
    assert_eq(w.groups[later].filters[1].value.name, 'ore')
    apply.assignment_patch(w.player, p.index, 2, { blocks = { { items = { { name = 'ore', min = 25 } } } } })
    assert_eq(w.groups[earlier].filters[1].value.name, 'ore')
    assert_nil(w.groups[later])
    apply.assignment_remove(w.player, p.index, 2)
    assert_nil(w.groups[earlier])
    assert_eq(w.groups[later].filters[1].value.name, 'ore')
    assert_eq(filters.list(p)[1].items[1].min, 15)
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
    assert_eq(sections[1].filters[1].value.name, 'ore')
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

apply.refresh_force, apply.mount_amount, apply.mount_group, apply.unmount_amount = nil, nil, nil, nil
apply.find_element = nil
storage, settings, game, prototypes = nil, nil, nil, nil
