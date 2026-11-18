local own_section = require('logic.own_section')

describe("the mod's own section", function()
  it('key and back, "*" is any quality', function()
    assert_eq(own_section.key('iron-plate', 'rare'), 'iron-plate|rare')
    assert_eq(own_section.key('iron-plate', nil), 'iron-plate|*')
    assert_eq({ own_section.split('iron-plate|rare') }, { 'iron-plate', 'rare' })
    assert_eq({ own_section.split('iron-plate|*') }, { 'iron-plate' })
  end)

  it('filters: locks first, then transit, ordered by key', function()
    local result = { locks = { ['b|normal'] = true, ['a|normal'] = true }, transit = { ['c|normal'] = true }, release = {} }
    assert_eq(own_section.filters(result, 'nauvis'), {
      { key = 'a|normal', min = 0, request_from = 'all' },
      { key = 'b|normal', min = 0, request_from = 'all' },
      { key = 'c|normal', min = 0, request_from = 'platforms', import_from = 'nauvis' },
    })
  end)

  it('in flight there is no transit', function()
    local result = { locks = {}, transit = { ['c|normal'] = true }, release = {} }
    assert_eq(own_section.filters(result, nil), {})
  end)

  it('comparing the own section with the written one', function()
    local desired = { { key = 'a|normal', min = 0, request_from = 'all' } }
    assert_true(own_section.same({ { key = 'a|normal', request_from = 'all' } }, desired))
    assert_false(own_section.same({}, desired))
    assert_false(own_section.same({ { key = 'a|normal', min = 50, request_from = 'platforms', import_from = 'nauvis' } }, desired))
  end)
end)
