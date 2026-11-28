local filters = require('prototypes.filters')

describe('the v2 filter entity', function()
  it('parses its own group names and rejects foreign ones', function()
    local parsed = assert(filters.parse('⚙ Orbital Logistics — v2 p3 f2 reserve lock · Медь'))
    assert_eq({ parsed.platform_index, parsed.id, parsed.kind, parsed.role, parsed.name },
      { 3, 2, 'reserve', 'lock', 'Медь' })
    assert_nil(filters.parse('UI depot [depot:nauvis]'))
    assert_nil(filters.parse('⚙ Orbital Logistics — v2 p3 f9 unknown req · x'))
    assert_true(filters.is_service('⚙ Orbital Logistics — v2 p3 f2 reserve lock · Медь'))
    assert_false(filters.is_service('UI depot [depot:nauvis]'))
  end)

  it('compiles reserve: planet intake plus always-on lock', function()
    local plan = filters.compile({
      id = 1, kind = 'reserve', source = 'planet', name = 'Медь',
      from = { nauvis = true }, items = { { name = 'copper-plate', min = 500 } },
    })
    assert_eq(#plan, 2)
    assert_eq(plan[1].role, 'req')
    assert_eq(plan[1].phase, 'always')
    assert_eq({ plan[1].slots[1].name, plan[1].slots[1].min, plan[1].slots[1].import_from },
      { 'copper-plate', 500, 'nauvis' })
    assert_eq(plan[2].role, 'lock')
    assert_eq({ plan[2].slots[1].name, plan[2].slots[1].min }, { 'copper-plate', 0 })
  end)

  it('compiles reserve with platform refill as a docked pull phase', function()
    local plan = filters.compile({
      id = 1, kind = 'reserve', source = 'any', name = '', from = {},
      items = { { name = 'iron-plate', min = 100 } },
    })
    assert_eq(#plan, 3)
    assert_eq(plan[1].role, 'req')
    assert_eq({ plan[1].slots[1].import_from }, { nil })
    assert_eq(plan[2].role, 'pull')
    assert_eq(plan[2].phase, 'docked')
    assert_eq(plan[3].role, 'lock')
  end)

  it('compiles transport: any source is one all-request and a holding lock', function()
    local plan = filters.compile({
      id = 2, kind = 'transport', source = 'any', name = '', from = {}, to = {},
      items = { { name = 'coal', min = 20 } },
    })
    assert_eq(#plan, 2)
    assert_eq(plan[1].role, 'req')
    assert_true(plan[1].all)
    assert_eq(plan[1].slots[1].source, 'all')
    assert_eq(plan[2].role, 'lock')
    assert_eq(plan[2].phase, 'hold')
  end)

  it('compiles depot by supply direction', function()
    local up = filters.compile({ id = 3, kind = 'depot', supply = 'platform', name = '', from = {}, to = {},
      items = { { name = 'iron-plate', min = 100 } } })
    assert_eq({ up[1].role, up[2].role }, { 'req', 'lock' })
    local down = filters.compile({ id = 3, kind = 'depot', supply = 'planet', name = '', from = {}, to = {},
      items = { { name = 'iron-plate', min = 100 } } })
    assert_eq(#down, 1)
    assert_eq(down[1].role, 'pull')
  end)

  it('item slots expand per planet in From', function()
    local plan = filters.compile({
      id = 4, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true, vulcanus = true },
      items = { { name = 'iron-plate', min = 10 } },
    })
    assert_eq(#plan[1].slots, 2)
    assert_eq(plan[1].slots[1].import_from, 'nauvis')
    assert_eq(plan[1].slots[2].import_from, 'vulcanus')
  end)

  it('an empty filter writes no sections', function()
    local empty = filters.compile({ id = 5, kind = 'reserve', source = 'any', name = '', from = {}, items = {} })
    assert_eq(#empty, 3)
    assert_nil(next(filters.written_roles(empty)))
    local depot = filters.compile({ id = 6, kind = 'depot', supply = 'planet', name = '', from = {}, items = {
      { name = 'coal', min = 20 },
    } })
    assert_eq(filters.written_roles(depot), { pull = true })
  end)

  it('transition: a rename moves every written role, an item edit only rewrites', function()
    local before = { id = 1, kind = 'reserve', source = 'any', name = 'Iron', from = {}, items = { { name = 'iron-plate', min = 10 } } }
    local renamed = { id = 1, kind = 'reserve', source = 'any', name = 'Steel', from = {}, items = before.items }
    assert_eq(filters.transition(before, renamed, 3), { req = 'move', pull = 'move', lock = 'move' })
    local edited = { id = 1, kind = 'reserve', source = 'any', name = 'Iron', from = {}, items = { { name = 'iron-plate', min = 20 } } }
    assert_eq(filters.transition(before, edited, 3), { req = 'write', pull = 'write', lock = 'write' })
  end)

  it('transition: a kind change moves shared roles and drops or creates the rest', function()
    local reserve = { id = 2, kind = 'reserve', source = 'planet', name = '', from = {}, items = { { name = 'coal', min = 5 } } }
    local down = { id = 2, kind = 'depot', supply = 'planet', name = '', from = {}, items = reserve.items }
    assert_eq(filters.transition(reserve, down, 3), { req = 'drop', pull = 'write', lock = 'drop' })
    local up = { id = 2, kind = 'depot', supply = 'platform', name = '', from = {}, items = reserve.items }
    assert_eq(filters.transition(reserve, up, 3), { req = 'move', lock = 'move' })
  end)

  it('transition: losing the items drops the sections, a new filter only writes', function()
    local before = { id = 3, kind = 'transport', source = 'any', name = '', from = {}, to = {}, items = { { name = 'coal', min = 5 } } }
    local empty = { id = 3, kind = 'transport', source = 'any', name = '', from = {}, to = {}, items = {} }
    assert_eq(filters.transition(before, empty, 3), { req = 'drop', lock = 'drop' })
    assert_eq(filters.transition(nil, before, 3), { req = 'write', lock = 'write' })
  end)

  it('phases: pull opens only on orbit with the orbit as import', function()
    local filter = { id = 1, kind = 'transport', source = 'platforms', name = '', from = {}, to = {}, items = {} }
    local active, import_from = filters.phase(filter, 'pull', 'nauvis')
    assert_true(active)
    assert_eq(import_from, 'nauvis')
    active = filters.phase(filter, 'pull', nil)
    assert_false(active)
    active = filters.phase(filter, 'req', nil)
    assert_true(active)
  end)

  it('phases: transport lock holds everywhere but the destination', function()
    local filter = { id = 2, kind = 'transport', source = 'any', name = '', from = {},
      to = { aquilo = true }, items = {} }
    assert_true(filters.phase(filter, 'lock', 'nauvis'))
    assert_false(filters.phase(filter, 'lock', 'aquilo'))
    assert_true(filters.phase(filter, 'lock', nil))
  end)

  it('phases: transport with empty To holds over the From planets', function()
    local filter = { id = 3, kind = 'transport', source = 'planet', name = '',
      from = { nauvis = true }, to = {}, items = {} }
    assert_true(filters.phase(filter, 'lock', 'nauvis'))
    assert_false(filters.phase(filter, 'lock', 'vulcanus'))
  end)

  it('phases: reserve lock is always on', function()
    local filter = { id = 4, kind = 'reserve', source = 'planet', name = '', from = {}, to = {}, items = {} }
    assert_true(filters.phase(filter, 'lock', 'nauvis'))
    assert_true(filters.phase(filter, 'lock', nil))
  end)

  it('board positions travel with the items and never reach the sections', function()
    local plan = filters.compile({
      id = 5, kind = 'reserve', source = 'planet', name = '', from = {},
      items = { { name = 'iron-plate', min = 10, pos = 4 }, { name = 'copper-plate', min = 20, pos = 2 } },
    })
    -- The array is the board order: the sections list the items as given.
    assert_eq({ plan[1].slots[1].name, plan[1].slots[2].name }, { 'iron-plate', 'copper-plate' })
    assert_nil(plan[1].slots[1].pos)
    assert_nil(plan[2].slots[2].pos)
  end)

  it('a record without blocks is one inline block with its items', function()
    local legacy = { items = { { name = 'coal', min = 5 } } }
    local blocks = filters.blocks_of(legacy)
    assert_eq(#blocks, 1)
    assert_nil(blocks[1].group)
    assert_true(blocks[1].active)
    assert_eq({ blocks[1].items[1].name, blocks[1].items[1].min }, { 'coal', 5 })
    local own = { blocks = { { group = 'Base' } } }
    assert_eq(filters.blocks_of(own), own.blocks)
  end)

  it('copy_blocks owns its tables and keeps items only of an inline block', function()
    local copy = filters.copy_blocks({
      items = {},
      blocks = {
        { group = 'Base', active = false },
        { items = { { name = 'coal', min = 5, pos = 3 } } },
      },
    })
    assert_eq({ copy[1].group, copy[1].active, copy[1].items }, { 'Base', false, nil })
    assert_eq({ copy[2].group, copy[2].active }, { nil, true })
    assert_eq({ copy[2].items[1].name, copy[2].items[1].min, copy[2].items[1].pos }, { 'coal', 5, 3 })
  end)

  it('resolve merges the active inline blocks and keeps the larger minimum of a shared item', function()
    local platform = { hub = nil }
    local filter = { blocks = {
      { items = { { name = 'coal', min = 5 }, { name = 'iron-ore', min = 10 } } },
      { active = false, items = { { name = 'copper-ore', min = 50 } } },
      { items = { { name = 'coal', min = 8, pos = 1 }, { name = 'stone', min = 1.9 } } },
    } }
    local items = filters.resolve(platform, filter)
    assert_eq(#items, 3)
    assert_eq({ items[1].name, items[1].min }, { 'coal', 8 })
    assert_eq({ items[2].name, items[2].min }, { 'iron-ore', 10 })
    assert_eq({ items[3].name, items[3].min }, { 'stone', 1 })
    -- A linked block needs a force to read the group; without a hub it is empty.
    local linked = { blocks = { { group = 'Base' }, { items = { { name = 'coal', min = 2 } } } } }
    assert_eq(#filters.resolve(platform, linked), 1)
  end)

  it('an assignment may have no groups at all', function()
    local filter = { blocks = {} }
    assert_eq(#filters.blocks_of(filter), 0)
    assert_eq(#filters.copy_blocks(filter), 0)
    assert_eq(#filters.resolve({ hub = nil }, filter), 0)
    local plan = filters.compile({ id = 1, kind = 'reserve', source = 'planet', name = '', from = {}, items = {} })
    assert_nil(next(filters.written_roles(plan)))
  end)
end)
