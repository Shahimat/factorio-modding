local items_available = require('prototypes.items_available')

describe('items available for a force', function()
  it('offers raw items and items of an unlocked recipe, hides locked and hidden ones', function()
    local items = { wood = false, ['iron-plate'] = false, ['rocket-part'] = false, coin = true }
    local recipes = {
      { unlock = false, products = { 'wood' }, enabled = true },
      { unlock = true, products = { 'iron-plate' }, enabled = true },
      { unlock = true, products = { 'rocket-part' }, enabled = false },
    }
    assert_eq(items_available.available(items, recipes), { 'iron-plate', 'wood' })
  end)

  it('counts an item as available as soon as one of its openers is enabled', function()
    local items = { x = false, y = false }
    local recipes = {
      { unlock = true, products = { 'x' }, enabled = false },
      { unlock = true, products = { 'x' }, enabled = true },
      { unlock = true, products = { 'y' }, enabled = false },
      { unlock = true, products = { 'y' }, enabled = false },
    }
    assert_eq(items_available.available(items, recipes), { 'x' })
  end)

  it('sorts the names and tolerates missing tables', function()
    assert_eq(items_available.available({ b = false, a = false }, {}), { 'a', 'b' })
    assert_eq(items_available.available(nil, nil), {})
  end)

  it('turns the names into the chooser filter the game requires', function()
    assert_eq(items_available.filters({ 'iron-plate', 'wood' }), {
      { filter = 'name', name = { 'iron-plate', 'wood' } },
    })
    assert_eq(items_available.filters(nil), { { filter = 'name', name = {} } })
  end)

  it('retains the chooser version across reloading Lua and invalidates only the changed force', function()
    local previous_storage = storage
    storage = {}
    local first, second = {name = 'first'}, {name = 'second'}
    items_available.invalidate(first.name)
    local version = items_available.version(first)
    package.loaded['prototypes.items_available'] = nil
    local restored = require('prototypes.items_available')
    package.loaded['prototypes.items_available'] = items_available
    assert_eq(restored.version(first), version)
    assert_eq(restored.version(second), 0)
    restored.invalidate(second.name)
    assert_eq(restored.version(first), version)
    assert_true(restored.version(second) > version)
    restored.invalidate()
    assert_eq(restored.version(first), restored.version(second))
    storage = previous_storage
  end)
end)
