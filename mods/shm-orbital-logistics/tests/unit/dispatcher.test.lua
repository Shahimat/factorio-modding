local dispatcher = require('prototypes.dispatcher')

describe('the pod dispatcher policy', function()
  it('takes and gives only where the assignment allows it', function()
    local transport = { kind = 'transport', source = 'platforms', from = { nauvis = true }, to = { aquilo = true } }
    assert_true(dispatcher.takes(transport, 'nauvis'))
    assert_false(dispatcher.takes(transport, 'fulgora'))
    assert_false(dispatcher.takes(transport, nil))
    assert_true(dispatcher.gives(transport, 'aquilo'))
    assert_false(dispatcher.gives(transport, 'nauvis'))
    assert_false(dispatcher.gives(transport, nil))
    -- The transport sink: to the planet only the dispatcher gives nothing.
    transport.sink = 'planet'
    assert_false(dispatcher.gives(transport, 'aquilo'))
    transport.sink = 'platforms'
    assert_true(dispatcher.gives(transport, 'aquilo'))
    -- The reserve never gives; planet-only assignments take no pods.
    assert_false(dispatcher.gives({ kind = 'reserve', from = {}, to = {} }, 'aquilo'))
    assert_false(dispatcher.takes({ kind = 'reserve', source = 'planet', from = {}, to = {} }, 'aquilo'))
    -- A depot with the proxy gives to collectors on a working orbit only.
    local depot = { kind = 'depot', proxy = true, supply = 'planet', from = { nauvis = true } }
    assert_true(dispatcher.gives(depot, 'nauvis'))
    assert_false(dispatcher.gives(depot, 'fulgora'))
    depot.proxy = false
    assert_false(dispatcher.gives(depot, 'nauvis'))
    -- Only the depot supplied by platforms holds its cargo for collectors.
    local down = { kind = 'depot', proxy = true, supply = 'planet', from = { nauvis = true } }
    local up = { kind = 'depot', proxy = true, supply = 'platform', from = { nauvis = true } }
    assert_true(dispatcher.holds_for_collectors(down, 'nauvis'))
    assert_false(dispatcher.holds_for_collectors(down, 'fulgora'))
    assert_false(dispatcher.holds_for_collectors(up, 'nauvis'))
  end)

  it('roles of a hub: takes, gives the items of its giving assignments, holds for collectors', function()
    local entry = { filters = {
      { kind = 'reserve', source = 'platforms', from = {}, to = {}, items = { { name = 'iron-plate', min = 100 } } },
      { kind = 'transport', source = 'platforms', from = { vulcanus = true }, to = { nauvis = true },
        items = { { name = 'copper-plate', min = 50 }, { name = 'iron-plate', quality = 'rare', min = 5 } } },
    } }
    local takes, gives, holds, given = dispatcher.roles(entry, 'nauvis')
    assert_true(takes)
    assert_true(gives)
    assert_false(holds)
    assert_true(given.any['copper-plate|normal'])
    assert_true(given.transport['copper-plate|normal'])
    assert_true(given.transport['iron-plate|rare'])
    assert_nil(given.any['iron-plate|normal'])
    -- In flight the hub is neither.
    takes, gives, holds = dispatcher.roles(entry, nil)
    assert_false(takes or gives or holds)
    -- A depot supplied by platforms with the proxy takes, gives and holds;
    -- it gives to collectors, but never counts as a transport supplier.
    local depot = { filters = { { kind = 'depot', proxy = true, supply = 'planet', from = {},
      items = { { name = 'iron-plate', min = 10 } } } } }
    takes, gives, holds, given = dispatcher.roles(depot, 'nauvis')
    assert_true(takes and gives and holds)
    assert_true(given.any['iron-plate|normal'])
    assert_nil(given.transport['iron-plate|normal'])
  end)

  it('wants is the shortage with the cargo in transit, without the items the hub gives here as a transport', function()
    local reserve = { kind = 'reserve', source = 'platforms', from = {}, to = {},
      items = { { name = 'iron-plate', min = 200 }, { name = 'copper-plate', min = 100 } } }
    local IRON, COPPER = 'iron-plate|normal', 'copper-plate|normal'
    local wants = dispatcher.wants(reserve, 'nauvis', { [IRON] = 50, [COPPER] = 100 }, { [IRON] = 50 }, nil)
    assert_eq(wants[IRON], 100)
    assert_nil(wants[COPPER])
    -- A filled recipient wants nothing.
    assert_nil(next(dispatcher.wants(reserve, 'nauvis', { [IRON] = 200, [COPPER] = 100 }, {}, nil)))
    -- The anti-cycle rule: an item the hub gives here as a transport is not taken here.
    wants = dispatcher.wants(reserve, 'nauvis', {}, {}, { [IRON] = true })
    assert_nil(wants[IRON])
    assert_eq(wants[COPPER], 100)
    -- A planet-only assignment takes no pods, wherever the platform stands.
    local planets = { kind = 'reserve', source = 'planet', from = {}, to = {}, items = { { name = 'iron-plate', min = 200 } } }
    assert_nil(next(dispatcher.wants(planets, 'nauvis', {}, {}, nil)))
    -- Another quality is another item: normal stock does not fill a rare shortage.
    local rare = { kind = 'reserve', source = 'platforms', from = {}, to = {}, items = { { name = 'iron-plate', quality = 'rare', min = 50 } } }
    assert_eq(dispatcher.wants(rare, 'nauvis', { [IRON] = 500 }, {}, nil)['iron-plate|rare'], 50)
    assert_nil(dispatcher.wants(rare, 'nauvis', { ['iron-plate|rare'] = 50 }, {}, nil)['iron-plate|rare'])
  end)

  it('plan spreads the shortage over the donors in turn within the pod budget', function()
    local IRON, COPPER = 'iron-plate|normal', 'copper-plate|normal'
    local wants = { [IRON] = 500, [COPPER] = 80 }
    local donors = {
      { index = 2, items = { [IRON] = true }, stock = { [IRON] = 300 } },
      { index = 3, items = { [IRON] = true, [COPPER] = true }, stock = { [IRON] = 1000, [COPPER] = 30 } },
      { index = 4, items = { [COPPER] = true }, stock = { [COPPER] = 1000 } },
    }
    local budget = { left = 6 }
    local sends = dispatcher.plan(wants, donors, budget, 1)
    -- Copper sorts before iron; the first donor has no copper, the last no iron.
    assert_eq(sends, {
      { donor = 3, item = COPPER, amount = 30 },
      { donor = 4, item = COPPER, amount = 50 },
      { donor = 2, item = IRON, amount = 300 },
      { donor = 3, item = IRON, amount = 200 },
    })
    assert_eq(budget.left, 2)
    assert_eq(donors[2].stock[IRON], 800)
    assert_eq(donors[3].stock[COPPER], 950)
  end)

  it('plan stops at the budget and never sends from the recipient itself', function()
    local IRON = 'iron-plate|normal'
    local donors = {
      { index = 1, items = { [IRON] = true }, stock = { [IRON] = 1000 } },
      { index = 2, items = { [IRON] = true }, stock = { [IRON] = 1000 } },
    }
    local budget = { left = 1 }
    local sends = dispatcher.plan({ [IRON] = 1500 }, donors, budget, 1)
    assert_eq(#sends, 1)
    assert_eq(sends[1], { donor = 2, item = IRON, amount = 1000 })
    assert_eq(budget.left, 0)
    assert_eq(dispatcher.plan({ [IRON] = 10 }, {}, { left = 6 }, 1), {})
    assert_eq(dispatcher.plan({}, donors, { left = 6 }, 1), {})
  end)
end)
