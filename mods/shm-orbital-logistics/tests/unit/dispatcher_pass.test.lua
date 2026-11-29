-- Проход диспетчера (prototypes/dispatcher.lua, игровая часть) на фейковом
-- мире: индекс орбит, посещение получателей, ленивые остатки поставщиков,
-- «сухие» предметы прохода и настоящие pods.send на заглушках хаба и
-- капсулы. Чистая политика (roles, wants, plan) — dispatcher.test.lua;
-- исполнение настоящими капсулами на карте — world-набор assignments
-- (tests/ui/assignment-world.lua). Заглушки повторяют только те вызовы
-- игры, которые делают prototypes/pods.lua и dispatcher.lua.

local stubs = require('stubs.factorio')

-- Тесты исполняются при объявлении: заглушки стоят всё время файла.
local handle = stubs.install()
defines.inventory.hub_main = 2
defines.inventory.cargo_unit = 3
defines.logistic_member_index = { space_platform_hub_requester = 1 }
defines.cargo_destination = { station = 'station' }
prototypes = { item = { ['iron-plate'] = { stack_size = 100 } }, space_location = {} }

local IRON = 'iron-plate'
local created = {}
local unit = 0
-- Локальные имена объявлены до помощников: те захватывают их как upvalue.
local filters = require('prototypes.filters')
local dispatcher = require('prototypes.dispatcher')

local function stack(name, count)
  return { name = name, quality = { name = 'normal' }, count = count, prototype = { stack_size = 100 },
    valid_for_read = count > 0 }
end

--- Инвентарь хаба: стопки в массивной части (`#inv`, `inv[index]`), методы
--- вызываются через точку — как их вызывает pods.lua.
local function hub_inventory(counts)
  local inv = {}
  for name, count in pairs(counts) do
    local left = count
    while left > 0 do
      local size = math.min(left, 100)
      inv[#inv + 1] = stack(name, size)
      left = left - size
    end
  end
  inv.get_contents = function()
    local out = {}
    for index = 1, #inv do
      local entry = inv[index]
      if entry.valid_for_read then
        out[#out + 1] = { name = entry.name, quality = 'normal', count = entry.count }
      end
    end
    return out
  end
  inv.get_item_count = function(filter)
    local total = 0
    for index = 1, #inv do
      local entry = inv[index]
      if entry.valid_for_read and entry.name == filter.name and entry.quality.name == filter.quality then
        total = total + entry.count
      end
    end
    return total
  end
  inv.count_empty_stacks = function() return 100 end
  inv.get_insertable_count = function() return 100000 end
  inv.is_empty = function() return #inv == 0 end
  return inv
end

--- Груз капсулы: четыре слота по стопке в 100.
local function cargo_inventory()
  local cargo = {}
  for index = 1, 4 do
    local slot = { count = 0 }
    slot.transfer_stack = function(from, amount)
      local take = math.min(amount, from.count, 100 - slot.count)
      from.count = from.count - take
      if from.count <= 0 then from.valid_for_read = false end
      slot.count = slot.count + take
      slot.name = from.name
    end
    cargo[index] = slot
  end
  cargo.get_contents = function()
    local out = {}
    for index = 1, #cargo do
      local slot = cargo[index]
      if slot.count > 0 then
        out[#out + 1] = { name = slot.name, quality = 'normal', count = slot.count }
      end
    end
    return out
  end
  cargo.is_empty = function()
    for index = 1, #cargo do
      if cargo[index].count > 0 then return false end
    end
    return true
  end
  return cargo
end

--- Хаб: инвентарь, точка запросчика с грузом в пути (`in_transit`), без
--- секций; каждая созданная капсула попадает в `created`. `reads` считает
--- чтения остатка и груза в пути (pods.read).
local function hub(counts)
  unit = unit + 1
  local value = { valid = true, type = 'space-platform-hub', unit_number = unit, in_transit = {}, reads = 0 }
  local inv = hub_inventory(counts)
  value.get_inventory = function(kind)
    assert_eq(kind, defines.inventory.hub_main)
    return inv
  end
  value.get_logistic_point = function(kind)
    assert_eq(kind, defines.logistic_member_index.space_platform_hub_requester)
    value.reads = value.reads + 1
    return { targeted_items_deliver = value.in_transit }
  end
  value.get_logistic_sections = function() return { sections_count = 0 } end
  value.create_cargo_pod = function()
    local pod = { valid = true, cargo = cargo_inventory() }
    pod.get_inventory = function(kind)
      assert_eq(kind, defines.inventory.cargo_unit)
      return pod.cargo
    end
    pod.destroy = function() end
    -- Назначение получателя: груз капсулы сразу виден ему в пути — как в
    -- игре (targeted_items_deliver с тика назначения).
    setmetatable(pod, { __newindex = function(self, key, destination)
      if key == 'cargo_pod_destination' then
        rawset(self, key, destination)
        for _, entry in ipairs(pod.cargo.get_contents()) do
          table.insert(destination.station.in_transit, { name = entry.name, quality = 'normal', count = entry.count })
        end
      end
    end })
    created[#created + 1] = pod
    return pod
  end
  return value
end

local function platform(index, hub_value, location)
  return { index = index, valid = true, hub = hub_value, force = { name = 'player' }, scheduled_for_deletion = 0,
    space_location = location and { name = location } or nil }
end

--- Назначение платформы в реестре — как его оставляет filters.set: запись,
--- место в кеше и индекс орбиты.
local function assign(platform_value, filter)
  filter.id = 1
  filter.from, filter.to, filter.items = filter.from or {}, filter.to or {}, filter.items or {}
  filter.proxy = filter.proxy == true
  filter.supply = filter.supply == 'planet' and 'planet' or 'platform'
  storage.v2[platform_value.index] = { next_id = 2, filters = { filter }, sections = {}, applied_location = false }
  filters.locate(platform_value)
  dispatcher.index(platform_value)
end

--- Транспорт, которому «Куда» разрешает отдать предмет на Наувисе.
local function transport(name)
  return { name = name, kind = 'transport', source = 'platforms', from = { vulcanus = true }, to = { nauvis = true },
    items = { { name = IRON, min = 400 } } }
end

--- Запас с источником «Платформы», принимающий на любой стоянке.
local function reserve(name, min)
  return { name = name, kind = 'reserve', source = 'platforms', items = { { name = IRON, min = min } } }
end

--- Склад «снабжаем планету» с прокси на Наувисе.
local function depot(name)
  return { name = name, kind = 'depot', supply = 'planet', from = { nauvis = true }, proxy = true,
    items = { { name = IRON, min = 100 } } }
end

local function iron(hub_value)
  return hub_value.get_inventory(defines.inventory.hub_main).get_item_count{ name = IRON, quality = 'normal' }
end

--- Железо в грузе капсулы: в фейковом мире капсула уносит стопки из хаба и
--- не садится — получателя наполняет только игра.
local function cargo_of(pod)
  local total = 0
  for _, entry in ipairs(pod.get_inventory(defines.inventory.cargo_unit).get_contents()) do
    total = total + entry.count
  end
  return total
end

local function indexed(...)
  local list = {}
  for _, platform_value in ipairs({ ... }) do
    list[#list + 1] = { index = platform_value.index, platform = platform_value }
  end
  return list
end

local function fresh()
  created, unit = {}, 0
  storage.v2 = {}
  dispatcher.reset()
end

describe('the pod dispatcher pass on a fake world', function()
  it('moves the shortage from a transport to a reserve by one pod and stays idle after it', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    local list = indexed(giver, taker)
    dispatcher.pass(list, 100)
    assert_eq(1, #created)
    assert_eq(taker_hub, created[1].cargo_pod_destination.station)
    assert_eq(200, cargo_of(created[1]))
    assert_eq(200, iron(giver_hub))
    assert_eq(0, iron(taker_hub))
    assert_eq(200, storage.dispatch.seen[2].items[IRON .. '|normal'])
    -- Квота набрана: следующий проход ничего не отправляет.
    dispatcher.pass(list, 110)
    assert_eq(1, #created)
  end)

  it('counts the cargo in transit and reads only the donors the plan reached', function()
    fresh()
    local first_hub, second_hub, taker_hub = hub({ [IRON] = 400 }), hub({ [IRON] = 400 }), hub({})
    taker_hub.in_transit = { { name = IRON, quality = 'normal', count = 200 } }
    local first = platform(1, first_hub, 'nauvis')
    local second = platform(2, second_hub, 'nauvis')
    local taker = platform(3, taker_hub, 'nauvis')
    assign(first, transport('a'))
    assign(second, transport('b'))
    assign(taker, reserve('in', 200))
    local list = indexed(first, second, taker)
    dispatcher.pass(list, 100)
    -- 200 в пути закрывают недостачу 200: капсулы нет, поставщики не читались.
    assert_eq(0, #created)
    assert_eq(0, first_hub.reads)
    assert_eq(0, second_hub.reads)
    -- Недостача сверх груза в пути берётся у первого поставщика.
    taker_hub.in_transit[1].count = 50
    dispatcher.pass(list, 110)
    assert_eq(1, #created)
    assert_eq(150, cargo_of(created[1]))
    assert_eq(250, iron(first_hub))
    assert_eq(400, iron(second_hub))
    assert_eq(1, first_hub.reads)
    assert_eq(0, second_hub.reads)
  end)

  it('skips a platform destroyed or left without a hub since the circle cache', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    local list = indexed(giver, taker)
    taker.valid = false
    dispatcher.pass(list, 100)
    assert_eq(0, #created)
    taker.valid = true
    taker_hub.valid = false
    dispatcher.pass(list, 110)
    assert_eq(0, #created)
    assert_eq(0, taker_hub.reads)
    -- Живой получатель снова: остаток и вместимость прочитаны, капсула ушла.
    taker_hub.valid = true
    dispatcher.pass(list, 120)
    assert_eq(1, #created)
    assert_eq(2, taker_hub.reads)
  end)

  it('stops serving a hub that lost its last assignment', function()
    fresh()
    local giver_hub, taker_hub = hub({ [IRON] = 400 }), hub({})
    local giver = platform(1, giver_hub, 'nauvis')
    local taker = platform(2, taker_hub, 'nauvis')
    assign(giver, transport('out'))
    assign(taker, reserve('in', 200))
    -- filters.remove очищает назначения и зовёт hook: диспетчер снимает хаб
    -- с орбиты до следующего прохода.
    storage.v2[1].filters = {}
    dispatcher.index(giver)
    dispatcher.pass(indexed(giver, taker), 100)
    assert_eq(0, #created)
    assert_eq(400, iron(giver_hub))
    assert_nil(storage.dispatch.where[1])
    assert_nil(storage.dispatch.given[1])
  end)

  it('keeps the item a depot found dry from stopping a reserve served by a depot supplier', function()
    fresh()
    local depot_hub, store_hub, reserve_hub = hub({}), hub({ [IRON] = 100 }), hub({})
    local depot_platform = platform(1, depot_hub, 'nauvis')
    local store = platform(2, store_hub, 'nauvis')
    local reserve_platform = platform(3, reserve_hub, 'nauvis')
    assign(depot_platform, depot('depot'))
    assign(store, depot('store'))
    assign(reserve_platform, reserve('reserve', 100))
    -- Склад не находит транспорта-поставщика и метит предмет «сухим» для складов.
    dispatcher.pass(indexed(depot_platform, store, reserve_platform), 100)
    assert_eq(0, iron(depot_hub))
    -- Запас получает предмет у склада-поставщика в том же проходе.
    assert_eq(1, #created)
    assert_eq(reserve_hub, created[1].cargo_pod_destination.station)
    assert_eq(100, cargo_of(created[1]))
    assert_eq(0, iron(store_hub))
  end)
end)

-- Заглушки ставятся на время файла: интерпретатор у всех файлов прогона один.
prototypes = nil
stubs.remove()
