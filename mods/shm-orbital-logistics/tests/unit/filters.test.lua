local filters = require('prototypes.filters')

local PLANETS = { nauvis = true, fulgora = true }
local NAUVIS, FULGORA = filters.req_role('nauvis'), filters.req_role('fulgora')

local function roles_of(plan)
  return filters.written_roles(plan)
end

describe('the assignment entity (code name filter)', function()
  it('parses its own group names, splits a request role into planet, and rejects foreign ones', function()
    local parsed = assert(filters.parse('⚙ Orbital Logistics — v2 p3 f2 reserve hold · Медь'))
    assert_eq({ parsed.platform_index, parsed.id, parsed.kind, parsed.base, parsed.place, parsed.name },
      { 3, 2, 'reserve', 'hold', nil, 'Медь' })
    local request = assert(filters.parse('⚙ Orbital Logistics — v2 p3 f2 reserve req_nauvis · Медь'))
    assert_eq({ request.role, request.base, request.place }, { 'req_nauvis', 'req', 'nauvis' })
    -- Sections of the former schemes are still recognised, so they can be dropped.
    assert_eq(filters.parse('⚙ Orbital Logistics — v2 p3 f2 reserve lock · Медь').base, 'lock')
    assert_eq(filters.parse('⚙ Orbital Logistics — v2 p3 f2 reserve req · Медь').base, 'req')
    assert_nil(filters.parse('UI depot [depot:nauvis]'))
    assert_nil(filters.parse('⚙ Orbital Logistics — v2 p3 f9 unknown req · x'))
    assert_true(filters.is_service('⚙ Orbital Logistics — v2 p3 f2 reserve req_nauvis · Медь'))
    assert_false(filters.is_service('UI depot [depot:nauvis]'))
  end)

  it('compiles reserve from planets: one request section per source planet plus the pad lock', function()
    local plan = filters.compile({
      id = 1, kind = 'reserve', source = 'planet', name = 'Медь',
      from = { nauvis = true }, items = { { name = 'copper-plate', min = 500 } },
    }, PLANETS)
    assert_eq({ plan[NAUVIS].role, plan[NAUVIS].place }, { 'req_nauvis', 'nauvis' })
    assert_eq({ plan[NAUVIS].slots[1].name, plan[NAUVIS].slots[1].min, plan[NAUVIS].slots[1].import_from },
      { 'copper-plate', 500, 'nauvis' })
    assert_eq(plan[filters.HOLD].role, 'hold')
    assert_eq({ plan[filters.HOLD].slots[1].name, plan[filters.HOLD].slots[1].min }, { 'copper-plate', 0 })
    assert_eq(roles_of(plan), { req_nauvis = true, hold = true })
  end)

  it('compiles reserve from platforms without any planet request', function()
    local plan = filters.compile({
      id = 1, kind = 'reserve', source = 'platforms', name = '', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 100 } },
    }, PLANETS)
    assert_nil(plan[NAUVIS])
    assert_eq({ plan[filters.HOLD].slots[1].name, plan[filters.HOLD].slots[1].min }, { 'iron-plate', 0 })
    assert_eq(roles_of(plan), { hold = true })
  end)

  it('compiles an empty From as a request section per planet of the map', function()
    local plan = filters.compile({
      id = 1, kind = 'reserve', source = 'any', name = '', from = {},
      items = { { name = 'iron-plate', min = 100 }, { name = 'copper-plate', min = 50 } },
    }, PLANETS)
    -- A section keeps one filter per item, so planets never share a section.
    assert_eq(#plan[FULGORA].slots, 2)
    assert_eq(plan[FULGORA].slots[1].import_from, 'fulgora')
    assert_eq(plan[NAUVIS].slots[2].name, 'copper-plate')
    assert_eq(roles_of(plan), { req_fulgora = true, req_nauvis = true, hold = true })
  end)

  it('compiles transport by its lists: a request per From planet, lock only with a non-empty To', function()
    local listed = filters.compile({
      id = 2, kind = 'transport', source = 'planet', name = '', from = { nauvis = true }, to = { aquilo = true },
      items = { { name = 'coal', min = 20 } },
    }, PLANETS)
    assert_eq(listed[NAUVIS].slots[1].import_from, 'nauvis')
    assert_eq(roles_of(listed), { req_nauvis = true, hold = true })
    -- «To» empty: the cargo is given everywhere but the sources — nothing to hold.
    local open = filters.compile({
      id = 2, kind = 'transport', source = 'any', name = '', from = { nauvis = true }, to = {},
      items = { { name = 'coal', min = 20 } },
    }, PLANETS)
    assert_eq(roles_of(open), { req_nauvis = true })
    -- Platform intake writes no planet request.
    local pods = filters.compile({
      id = 2, kind = 'transport', source = 'platforms', name = '', from = {}, to = { aquilo = true },
      items = { { name = 'coal', min = 20 } },
    }, PLANETS)
    assert_eq(roles_of(pods), { hold = true })
  end)

  it('compiles depot by direction: the planet fills it, or it never orders from the planet', function()
    local up = filters.compile({ id = 3, kind = 'depot', supply = 'platform', name = '', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 100 } } }, PLANETS)
    assert_eq(roles_of(up), { req_nauvis = true, hold = true })
    assert_eq(up[NAUVIS].slots[1].import_from, 'nauvis')
    local down = filters.compile({ id = 3, kind = 'depot', supply = 'planet', name = '', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 100 } } }, PLANETS)
    assert_eq(roles_of(down), { hold = true })
  end)

  it('an empty assignment writes no sections', function()
    local empty = filters.compile({ id = 5, kind = 'reserve', source = 'any', name = '', from = {}, items = {} }, PLANETS)
    assert_nil(next(roles_of(empty)))
    local depot = filters.compile({ id = 6, kind = 'depot', supply = 'planet', name = '', from = {}, items = {
      { name = 'coal', min = 20 },
    } }, PLANETS)
    assert_eq(roles_of(depot), { hold = true })
  end)

  it('place predicates: intake, pad giving, pods and working orbits', function()
    local reserve = { kind = 'reserve', source = 'planet', from = { nauvis = true }, to = {} }
    assert_true(filters.takes_from_planet(reserve, 'nauvis'))
    assert_false(filters.takes_from_planet(reserve, 'fulgora'))
    assert_false(filters.takes_from_planet(reserve, nil))
    assert_false(filters.gives_to_pad(reserve, 'nauvis'))
    local anywhere = { kind = 'reserve', source = 'platforms', from = {}, to = {} }
    assert_true(filters.takes_from_planet(anywhere, 'fulgora'))
    assert_true(filters.takes_pods(anywhere, 'fulgora'))
    assert_false(filters.takes_pods(reserve, 'nauvis'))
    assert_false(filters.takes_pods(anywhere, nil))

    local transport = { kind = 'transport', source = 'planet', from = { nauvis = true }, to = { aquilo = true } }
    assert_true(filters.gives_to_pad(transport, 'aquilo'))
    assert_false(filters.gives_to_pad(transport, 'nauvis'))
    assert_false(filters.gives_to_pad(transport, 'fulgora'))
    assert_true(filters.transport_gives(transport, 'aquilo'))
    assert_false(filters.transport_gives(transport, 'fulgora'))
    -- An empty «To» gives everywhere but the planets named in «From».
    local open = { kind = 'transport', source = 'planet', from = { nauvis = true }, to = {} }
    assert_true(filters.gives_to_pad(open, 'fulgora'))
    assert_false(filters.gives_to_pad(open, 'nauvis'))
    -- Both lists empty: no geographic limits at all.
    local free = { kind = 'transport', source = 'planet', from = {}, to = {} }
    assert_true(filters.gives_to_pad(free, 'nauvis'))
    assert_false(filters.gives_to_pad(free, nil))

    -- The transport sink: who gets the cargo at To.
    transport.sink = 'platforms'
    assert_false(filters.gives_to_pad(transport, 'aquilo'))
    assert_true(filters.transport_gives(transport, 'aquilo'))
    assert_true(filters.hold_active(transport, 'aquilo', false))
    transport.sink = 'planet'
    assert_true(filters.gives_to_pad(transport, 'aquilo'))
    assert_false(filters.hold_active(transport, 'aquilo', false))
    assert_false(filters.transport_gives(transport, 'aquilo'))
    assert_eq('any', filters.sink_of({ kind = 'transport' }))
    assert_eq('any', filters.sink_of({ kind = 'transport', sink = 'star' }))
    assert_true(filters.takes_from_planet(free, 'nauvis'))

    local down = { kind = 'depot', supply = 'planet', from = { nauvis = true } }
    assert_true(filters.working(down, 'nauvis'))
    assert_false(filters.working(down, 'fulgora'))
    assert_false(filters.working(down, nil))
    assert_true(filters.gives_to_pad(down, 'nauvis'))
    assert_false(filters.takes_from_planet(down, 'nauvis'))
    local up = { kind = 'depot', supply = 'platform', from = {} }
    assert_true(filters.takes_from_planet(up, 'fulgora'))
    assert_false(filters.gives_to_pad(up, 'fulgora'))
  end)

  it('a request section is on only over its own planet and, on a planet of both lists, only while short', function()
    local transport = { kind = 'transport', source = 'planet', from = { nauvis = true, fulgora = true },
      to = { fulgora = true, aquilo = true } }
    -- A source planet that is not a destination: always on, the request closes the pad itself.
    assert_true(filters.req_active(transport, 'nauvis', 'nauvis', false))
    assert_false(filters.req_active(transport, 'fulgora', 'nauvis', false))
    assert_false(filters.needs_deficit(transport, 'nauvis'))
    -- A planet of both lists: on only while the assignment is short.
    assert_true(filters.needs_deficit(transport, 'fulgora'))
    assert_true(filters.req_active(transport, 'fulgora', 'fulgora', true))
    assert_false(filters.req_active(transport, 'fulgora', 'fulgora', false))
    -- In flight nothing is on.
    assert_false(filters.req_active(transport, 'nauvis', nil, true))
    -- The reserve is never a giver: its request is never deficit-dependent.
    local reserve = { kind = 'reserve', source = 'planet', from = {}, to = {} }
    assert_false(filters.needs_deficit(reserve, 'nauvis'))
    assert_true(filters.req_active(reserve, 'nauvis', 'nauvis', false))
  end)

  it('the lock never stands next to an active request: it covers only the places the request does not close', function()
    local transport = { kind = 'transport', source = 'planet', from = { nauvis = true }, to = { aquilo = true } }
    assert_false(filters.hold_active(transport, 'nauvis', false))   -- request on, closes the pad
    assert_false(filters.hold_active(transport, 'aquilo', false))   -- the pad is allowed to take
    assert_true(filters.hold_active(transport, 'fulgora', false))   -- neither list: hold
    assert_true(filters.hold_active(transport, nil, false))         -- in flight
    -- Platform intake has no request: the lock covers every place the pad may not take.
    local pods = { kind = 'reserve', source = 'platforms', from = {}, to = {} }
    assert_true(filters.hold_active(pods, 'nauvis', false))
    -- A depot from platforms holds outside its working orbits and, with the proxy, while collectors are short.
    local down = { kind = 'depot', supply = 'planet', proxy = true, from = { nauvis = true } }
    assert_false(filters.hold_active(down, 'nauvis', false))
    assert_true(filters.hold_active(down, 'nauvis', true))
    assert_true(filters.hold_active(down, 'fulgora', false))
  end)

  it('deficit is the sum of the shortages with the cargo in transit', function()
    local filter = { items = { { name = 'iron-plate', min = 1000 }, { name = 'copper-plate', min = 500 } } }
    local keys = { ['iron-plate|normal'] = 200, ['copper-plate|normal'] = 600 }
    assert_eq(filters.deficit(filter, keys, { ['iron-plate|normal'] = 300 }), 500)
    assert_eq(filters.deficit(filter, { ['iron-plate|normal'] = 1000, ['copper-plate|normal'] = 500 }, {}), 0)
    assert_eq(filters.deficit({ items = {} }, {}, {}), 0)
    -- An item of another quality is another item: rare stock does not count
    -- for the normal plate, and the other way round.
    local rare = { items = { { name = 'iron-plate', quality = 'rare', min = 100 } } }
    assert_eq(filters.deficit(rare, { ['iron-plate|normal'] = 500 }, {}), 100)
    assert_eq(filters.deficit(rare, { ['iron-plate|rare'] = 40 }, {}), 60)
  end)

  it('transition: a rename moves every written role and drops the former scheme roles', function()
    local before = { id = 1, kind = 'reserve', source = 'planet', name = 'Iron', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 10 } } }
    local renamed = { id = 1, kind = 'reserve', source = 'planet', name = 'Steel', from = { nauvis = true },
      items = before.items }
    assert_eq(filters.transition(before, renamed, 3),
      { req_nauvis = 'move', hold = 'move', pull = 'drop', lock = 'drop', req = 'drop' })
    local edited = { id = 1, kind = 'reserve', source = 'planet', name = 'Iron', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 20 } } }
    assert_eq(filters.transition(before, edited, 3),
      { req_nauvis = 'write', hold = 'write', pull = 'drop', lock = 'drop', req = 'drop' })
  end)

  it('transition: a planet dropped from From drops its request section, an added one is written', function()
    local before = { id = 4, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true, fulgora = true },
      items = { { name = 'coal', min = 5 } } }
    local narrowed = { id = 4, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true }, items = before.items }
    assert_eq(filters.transition(before, narrowed, 3),
      { req_fulgora = 'drop', req_nauvis = 'write', hold = 'write', pull = 'drop', lock = 'drop', req = 'drop' })
    local widened = { id = 4, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true, fulgora = true, aquilo = true },
      items = before.items }
    assert_eq(filters.transition(before, widened, 3),
      { req_aquilo = 'write', req_fulgora = 'write', req_nauvis = 'write', hold = 'write', pull = 'drop', lock = 'drop', req = 'drop' })
  end)

  it('transition: a kind or source change drops or creates roles', function()
    -- A named source planet keeps the unit test independent of the map's planet list.
    local reserve = { id = 2, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true },
      items = { { name = 'coal', min = 5 } } }
    local down = { id = 2, kind = 'depot', supply = 'planet', name = '', from = { nauvis = true }, items = reserve.items }
    assert_eq(filters.transition(reserve, down, 3), { req_nauvis = 'drop', hold = 'move', pull = 'drop', lock = 'drop', req = 'drop' })
    local up = { id = 2, kind = 'depot', supply = 'platform', name = '', from = { nauvis = true }, items = reserve.items }
    assert_eq(filters.transition(reserve, up, 3),
      { req_nauvis = 'move', hold = 'move', pull = 'drop', lock = 'drop', req = 'drop' })
    local pods = { id = 2, kind = 'reserve', source = 'platforms', name = '', from = { nauvis = true }, items = reserve.items }
    assert_eq(filters.transition(reserve, pods, 3), { req_nauvis = 'drop', hold = 'write', pull = 'drop', lock = 'drop', req = 'drop' })
  end)

  it('one item — one assignment: the smaller id keeps the item, the other assignment drops it', function()
    local resolved = {
      [3] = { { name = 'iron-plate', quality = 'normal', min = 100 } },
      [5] = { { name = 'iron-plate', quality = 'normal', min = 50 }, { name = 'copper-plate', quality = 'normal', min = 20 } },
    }
    local own, duplicates = filters.own_items(resolved, 3)
    assert_eq(#own, 1)
    assert_nil(next(duplicates))
    own, duplicates = filters.own_items(resolved, 5)
    assert_eq(#own, 1)
    assert_eq(own[1].name, 'copper-plate')
    assert_eq(duplicates, { ['iron-plate|normal'] = 3 })
    -- Without a rival every item is its own.
    assert_eq(#(filters.own_items({ [7] = resolved[5] }, 7)), 2)
    assert_eq(filters.item_owner_of(resolved, 'iron-plate|normal', 5), 3)
    -- The rival of assignment 3 is the larger id 5: 3 keeps the item regardless.
    assert_eq(filters.item_owner_of(resolved, 'iron-plate|normal', 3), 5)
    assert_nil(filters.item_owner_of(resolved, 'coal|normal', nil))
    -- Another quality is another item: the rare plate is nobody's rival here.
    assert_nil(filters.item_owner_of(resolved, 'iron-plate|rare', 5))
    -- A record without the quality field is the normal quality.
    assert_eq(filters.item_owner_of({ [1] = { { name = 'iron-plate', min = 1 } } }, 'iron-plate|normal', nil), 1)
  end)

  it('one item — one assignment: items kept by a smaller id are foreign, a larger id gives way', function()
    local resolved = { [2] = { { name = 'iron-plate', quality = 'normal', min = 10 } }, [4] = { { name = 'copper-plate', quality = 'normal', min = 10 } } }
    local items = { { name = 'iron-plate', min = 5 }, { name = 'copper-plate', min = 5 }, { name = 'coal', min = 1 } }
    -- For assignment 4 iron (id 2) is foreign, copper is its own, coal is free.
    assert_eq(filters.foreign_of(resolved, 4, items), { ['iron-plate|normal'] = 2 })
    -- For assignment 2 copper belongs to the larger id 4: the smaller id takes it.
    assert_eq(filters.foreign_of(resolved, 2, items), {})
    assert_eq(filters.foreign_of(resolved, 9, items), { ['iron-plate|normal'] = 2, ['copper-plate|normal'] = 4 })
    assert_eq(filters.foreign_of(resolved, 4, {}), {})
    -- The rare iron plate is free: only the normal one is kept by assignment 2.
    assert_eq(filters.foreign_of(resolved, 4, { { name = 'iron-plate', quality = 'rare', min = 5 } }), {})
  end)

  it('transition: losing the items drops the sections, a new assignment only writes', function()
    local before = { id = 3, kind = 'transport', source = 'planet', name = '', from = { nauvis = true }, to = { aquilo = true },
      items = { { name = 'coal', min = 5 } } }
    local empty = { id = 3, kind = 'transport', source = 'planet', name = '', from = { nauvis = true }, to = { aquilo = true },
      items = {} }
    assert_eq(filters.transition(before, empty, 3), { req_nauvis = 'drop', hold = 'drop', pull = 'drop', lock = 'drop', req = 'drop' })
    assert_eq(filters.transition(nil, before, 3), { req_nauvis = 'write', hold = 'write', pull = 'drop', lock = 'drop', req = 'drop' })
  end)

  it('board positions travel with the items and never reach the sections', function()
    local plan = filters.compile({
      id = 5, kind = 'reserve', source = 'planet', name = '', from = { nauvis = true },
      items = { { name = 'iron-plate', min = 10, pos = 4 }, { name = 'copper-plate', min = 20, pos = 2 } },
    }, PLANETS)
    -- The array is the board order: the sections list the items as given.
    assert_eq({ plan[NAUVIS].slots[1].name, plan[NAUVIS].slots[2].name }, { 'iron-plate', 'copper-plate' })
    assert_nil(plan[NAUVIS].slots[1].pos)
    assert_nil(plan[filters.HOLD].slots[2].pos)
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
    local plan = filters.compile({ id = 1, kind = 'reserve', source = 'planet', name = '', from = {}, items = {} }, PLANETS)
    assert_nil(next(roles_of(plan)))
  end)
end)
