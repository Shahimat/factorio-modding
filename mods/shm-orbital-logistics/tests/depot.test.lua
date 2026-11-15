local model = require('logic.depot')
local tags = require('logic.tags')
local resolver = require('logic.resolver')
local levels = { normal = 0, uncommon = 1, rare = 2, epic = 3, legendary = 5 }
local iron, copper = 'iron-plate|normal', 'copper-plate|normal'

local function section(tag, filters, multiplier)
  return { tag = tags.parse(tag), active = true, filters = filters, multiplier = multiplier or 1 }
end
local function filter(key, min, extra)
  local result = { key = key, min = min }
  for k, v in pairs(extra or {}) do result[k] = v end
  return result
end

describe('направленные склады', function()
  it('частичная выдача пополняется до min, native incoming не считается второй раз', function()
    assert_eq(model.missing(100, 30, 0), 70)
    assert_eq(model.missing(100, 30, 70), 0)
    assert_eq(model.missing(100, 110, 0), 0)
    assert_eq(model.missing(100, 0, 100), 0)
  end)
  it('одна политика применяется всему блоку с независимыми количествами', function()
    local filters = { filter(iron, 50), filter(copper, 20, { max = 100 }) }
    local policies = model.build({ section('[depot:*;down;proxy]',
      filters, 2) }, 'nauvis', levels)
    assert_eq(policies[iron].target, 100)
    assert_eq(policies[copper].target, 40)
    assert_eq(filters[2].max, 100)
    assert_true(policies[iron].proxy)
    assert_true(policies[copper].proxy)
  end)
  it('вне орбиты и в пути склад защищён и не работает', function()
    local sections = { section('[depot:nauvis;up]', { filter(iron, 50) }) }
    local policies = model.build(sections, 'vulcanus', levels)
    assert_false(policies[iron].working)
    assert_eq(policies[iron].protected, 50)
    assert_false(model.build(sections, nil, levels)[iron].working)
  end)
  it('одинаковые блоки складывают цели, разные политики конфликтуют', function()
    local a = section('[depot:*;down]', { filter(iron, 50) })
    local b = section('[depot:*;down]', { filter(iron, 30) })
    assert_eq(model.build({ a, b }, 'nauvis', levels)[iron].target, 80)
    b.tag.proxy = true
    local policies, conflicts = model.build({ a, b }, 'nauvis', levels)
    assert_eq(conflicts[iron], 'incompatible-policy')
    assert_true(policies[iron].guard)
  end)
  it('чужой запрос не получает новый all0, несовпадающее качество независимо', function()
    local a = section('[depot:*;down]', { filter(iron, 50) })
    local b = section('native', { filter(iron, 1) })
    local policies, conflicts = model.build({ a, b }, 'nauvis', levels)
    assert_eq(conflicts[iron], 'overlapping-request')
    assert_false(policies[iron].guard)
    b.filters[1].key = 'iron-plate|rare'
    assert_nil(select(2, model.build({ a, b }, 'nauvis', levels))[iron])
    b.filters[1].key, b.active = iron, false
    assert_nil(select(2, model.build({ a, b }, 'nauvis', levels))[iron])
  end)
  it('предикаты качества пересекаются, но не размножают положительную цель', function()
    local a = section('[depot:*;down]', { filter('iron-plate|rare', 0, { comparator = '≥' }) })
    local policies = model.build({ a }, 'nauvis', levels)
    assert_nil(policies[iron])
    assert_eq(policies['iron-plate|legendary'].target, 0)
    a.filters[1].max = 100
    assert_nil(select(2, model.build({ a }, 'nauvis', levels))['iron-plate|rare'])
    a.filters[1].min = 1
    assert_eq(select(2, model.build({ a }, 'nauvis', levels))['iron-plate|rare'], 'unsupported-filter')
  end)
  it('legacy-решатель не исполняет направленный склад вторым способом', function()
    local result = resolver.resolve({ location = nil, contents = {}, incoming = {},
      sections = { section('[depot:*;down]', { filter(iron, 50) }) } })
    assert_eq(result, { locks = {}, transit = {}, release = {} })
  end)
  it('донор отдаёт только сверх своего запаса и не отдаёт груз вне назначения', function()
    local reserve = section('[reserve]', { filter(iron, 30) })
    assert_eq(model.provider_available({ reserve }, 'nauvis', 'iron-plate', 'normal', 50, levels), 20)
    local cargo = section('[cargo→aquilo]', { filter(iron, 50) })
    assert_eq(model.provider_available({ cargo }, 'nauvis', 'iron-plate', 'normal', 50, levels), 0)
    assert_eq(model.provider_available({ cargo }, 'aquilo', 'iron-plate', 'normal', 50, levels), 50)
  end)
  it('свои склады не перекачивают друг другу; native platforms-запрос донора уважён', function()
    local warehouse = section('[depot:*]', { filter(iron, 50) })
    assert_eq(model.provider_available({ warehouse }, 'nauvis', 'iron-plate', 'normal', 100, levels), 0)
    assert_true(model.has_depot({ warehouse }, 'iron-plate', 'normal', levels))
    local native = section('native', { filter(iron, 0, { request_from = 'platforms' }) })
    assert_eq(model.provider_available({ native }, 'nauvis', 'iron-plate', 'normal', 100, levels), 0)
  end)
  it('привезённый груз распознаётся только на своей орбите', function()
    local cargo = section('[cargo→nauvis]', { filter(iron, 50) })
    assert_true(model.cargo_available({ cargo }, 'nauvis', 'iron-plate', 'normal', levels))
    assert_false(model.cargo_available({ cargo }, 'vulcanus', 'iron-plate', 'normal', levels))
  end)
end)
