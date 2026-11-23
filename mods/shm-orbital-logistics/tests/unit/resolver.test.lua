local resolver = require('prototypes.resolver')
local tags = require('prototypes.tags')

local PLATE = 'iron-plate|normal'

local function section(group, min, extra)
  extra = extra or {}
  return {
    index = extra.index,
    tag = tags.parse(group),
    active = extra.active ~= false,
    multiplier = extra.multiplier or 1,
    filters = {
      { key = extra.key or PLATE, min = min, request_from = extra.from or 'planet', import_from = extra.import_from },
    },
  }
end

local function hub(location, sections, contents, incoming)
  return { location = location, sections = sections, contents = contents or {}, incoming = incoming or {} }
end

describe('the resolver', function()
  it('without tags it does nothing — vanilla', function()
    local result = resolver.resolve(hub('nauvis', { section('Plates', 500) }, { [PLATE] = 500 }))
    assert_eq(result, { locks = {}, transit = {}, release = {} })
  end)

  it('own reserve is always locked', function()
    local result = resolver.resolve(hub('nauvis', { section('Fuel [reserve]', 200) }, { [PLATE] = 500 }))
    assert_eq(result.locks, { [PLATE] = true })
  end)

  it('own reserve with zero amount is not locked', function()
    local result = resolver.resolve(hub('nauvis', { section('[reserve]', 0) }, { [PLATE] = 5 }))
    assert_eq(result.locks, {})
  end)

  it('a player-disabled section is ignored', function()
    local result = resolver.resolve(hub('nauvis', { section('[reserve]', 200, { active = false }) }, { [PLATE] = 5 }))
    assert_eq(result.locks, {})
  end)

  it('cargo is locked outside destination and in flight, open at destination', function()
    local sections = { section('[cargo→aquilo]', 2000, { import_from = 'nauvis' }) }
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 2000 })).locks, { [PLATE] = true })
    assert_eq(resolver.resolve(hub(nil, sections, { [PLATE] = 2000 })).locks, { [PLATE] = true })
    assert_eq(resolver.resolve(hub('aquilo', sections, { [PLATE] = 2000 })).locks, {})
  end)

  it('[cargo] without destinations is vanilla and stays unlocked', function()
    local result = resolver.resolve(hub('nauvis', { section('[cargo]', 2000) }, { [PLATE] = 2000 }))
    assert_eq(result.locks, {})
  end)

  it('cargo with an all source is released at destination, with planet it is not', function()
    local collect = section('[cargo→fulgora]', 50000, { from = 'all', index = 3 })
    assert_eq(resolver.resolve(hub('fulgora', { collect }, { [PLATE] = 900 })).release, { [3] = true })
    assert_eq(resolver.resolve(hub('nauvis', { collect }, { [PLATE] = 900 })).release, {})
    local plain = section('[cargo→fulgora]', 500, { index = 2 })
    assert_eq(resolver.resolve(hub('fulgora', { plain }, { [PLATE] = 500 })).release, {})
  end)

  it('a depot is open at its own orbit, locked at a foreign one', function()
    local sections = { section('[depot:nauvis]', 2000, { multiplier = 5 }) }
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 10000 })).locks, {})
    assert_eq(resolver.resolve(hub('vulcanus', sections, { [PLATE] = 10000 })).locks, { [PLATE] = true })
  end)

  it('reserve and depot of one item: open while content exceeds the reserve', function()
    local sections = { section('[reserve]', 200), section('[depot:nauvis]', 300) }
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 500 })).locks, {})
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 200 })).locks, { [PLATE] = true })
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 150 })).locks, { [PLATE] = true })
  end)

  it('the section multiplier counts into the protected part', function()
    local sections = { section('[reserve]', 100, { multiplier = 3 }), section('[depot]', 100) }
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 300 })).locks, { [PLATE] = true })
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 301 })).locks, {})
  end)

  it('a depot holds an item while the orbit has cargo with it', function()
    local sections = { section('[depot:nauvis]', 100) }
    local result = resolver.resolve(hub('nauvis', sections, { [PLATE] = 100 }), { [PLATE] = true })
    assert_eq(result.locks, { [PLATE] = true })
  end)

  it('transit into a depot — while short of target counting incoming and the orbit has cargo', function()
    local sections = { section('[depot:nauvis]', 100, { multiplier = 2 }) }
    local contents = { [PLATE] = 50 }
    local incoming = { [PLATE] = 30 }
    assert_eq(resolver.resolve(hub('nauvis', sections, contents, incoming), { [PLATE] = true }).transit,
      { [PLATE] = true })
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 150 }, { [PLATE] = 50 }), { [PLATE] = true }).transit, {})
    assert_eq(resolver.resolve(hub('nauvis', sections, contents, incoming)).transit, {})
    assert_eq(resolver.resolve(hub('nauvis', sections, { [PLATE] = 200 }), { [PLATE] = true }).transit, {})
  end)

  it('a transit item gets no lock: the platforms request holds it anyway', function()
    local result = resolver.resolve(hub('nauvis', { section('[depot:nauvis]', 100) }, {}), { [PLATE] = true })
    assert_eq(result.transit, { [PLATE] = true })
    assert_eq(result.locks, {})
  end)
end)

describe('cargo the hub gives away at the orbit', function()
  it('cargo with a destination — offered at destination when present', function()
    local sections = { section('[cargo→nauvis]', 100) }
    assert_eq(resolver.cargo_offered(hub('nauvis', sections, { [PLATE] = 5 })), { [PLATE] = true })
    assert_eq(resolver.cargo_offered(hub('nauvis', sections, {})), {})
    assert_eq(resolver.cargo_offered(hub('vulcanus', sections, { [PLATE] = 5 })), {})
  end)

  it('untagged vanilla cargo — with import_from of another planet and a planet source', function()
    local vanilla = { section('Holmium', 100, { import_from = 'fulgora' }) }
    assert_eq(resolver.cargo_offered(hub('nauvis', vanilla, { [PLATE] = 5 })), { [PLATE] = true })
    local own = { section('Plates', 100, { import_from = 'nauvis' }) }
    assert_eq(resolver.cargo_offered(hub('nauvis', own, { [PLATE] = 5 })), {})
    local all = { section('Plates', 100, { import_from = 'fulgora', from = 'all' }) }
    assert_eq(resolver.cargo_offered(hub('nauvis', all, { [PLATE] = 5 })), {})
  end)
end)
