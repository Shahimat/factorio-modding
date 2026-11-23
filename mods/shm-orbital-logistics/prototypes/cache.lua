-- Кеш производных данных домена: фильтры секций и разбор меток групп.
-- Чтение фильтров — самая дорогая часть прохода (замер V-10: ~15 мс из
-- 16,6 на 40 платформах по 4×40 фильтров), поэтому игра читается только
-- по устаревании: событие правки слота или срок — каждая запись
-- перечитывается раз в несколько проходов, вразнобой. Кеш живёт в
-- `storage`, чтобы в мультиплеере он был у всех одинаковым. Канон
-- составного ключа групп `сила:имя` и признака формата force_scoped —
-- здесь; одноимённые группы разных сил не разделяют фильтры, сброс
-- и очистку.

local tags = require('prototypes.tags')
local item = require('prototypes.item')

local cache = {}

--- Через сколько проходов запись кеша перечитывается, даже если событий не
--- было: страховка на правки, о которых игра не сообщает.
cache.PASSES = 10

local function name_of(value)
  if value == nil then
    return nil
  end
  if type(value) == 'string' then
    return value
  end
  return value.name
end

local function state()
  storage.cache = storage.cache or { pass = 0, groups = {}, hubs = {} }
  local c = storage.cache
  -- Old saved caches used bare group names, which can collide even with a
  -- new composite key. Discard only derived data when introducing the scope.
  if not c.force_scoped then
    c.groups = {}
    c.force_scoped = true
  end
  return c
end

local function spread(seed)
  return seed % cache.PASSES
end

local function group_key(hub, name)
  return hub.force.index .. ':' .. name
end

--- Фильтры секции одним вызовом: `section.filters` дешевле, чем `get_slot`
--- по каждому слоту.
function cache.read(section)
  local filters = {}
  for slot_index, slot in pairs(section.filters) do
    local value = slot.value
    if value and value.name and (value.type == nil or value.type == 'item') then
      filters[#filters + 1] = {
        key = item.key(value.name, name_of(value.quality)),
        slot_index = slot_index,
        comparator = value.comparator,
        min = slot.min,
        max = slot.max,
        minimum_delivery_count = slot.minimum_delivery_count,
        request_from = slot.request_from,
        import_from = name_of(slot.import_from),
      }
    end
  end
  return filters
end

--- Кешированные фильтры секции: с группой — по силе и имени (хабы одной
--- группы внутри силы делят фильтры), без группы — по хабу и индексу
--- с проверкой числа фильтров.
function cache.filters(section, hub, index, group)
  local c = state()
  local entry
  if group ~= '' then
    entry = c.groups[group_key(hub, group)]
  else
    local per_hub = c.hubs[hub.unit_number]
    entry = per_hub and per_hub[index]
    if entry and entry.count ~= section.filters_count then
      entry = nil
    end
  end
  if entry and entry.expires > c.pass then
    return entry.filters
  end
  local filters = cache.read(section)
  entry = {
    filters = filters,
    count = section.filters_count,
    expires = c.pass + cache.PASSES + spread(group ~= '' and #group or hub.unit_number + index),
  }
  if group ~= '' then
    c.groups[group_key(hub, group)] = entry
  else
    c.hubs[hub.unit_number] = c.hubs[hub.unit_number] or {}
    c.hubs[hub.unit_number][index] = entry
  end
  return filters
end

--- Правка слота: сбросить кеш этой секции, а у секции с группой — всей группы.
function cache.on_slot_changed(event)
  local section = event.section
  if not (section and section.valid) then
    return
  end
  local c = state()
  local entity = event.entity
  local per_hub = entity and entity.valid and entity.unit_number and c.hubs[entity.unit_number]
  if per_hub then
    per_hub[section.index] = nil
  end
  if section.group ~= '' then
    c.groups[group_key(section.owner, section.group)] = nil
  end
end

--- Своя секция переписана — её запись в кеше устарела. Без этого мод на
--- следующем проходе не узнавал свою опустевшую секцию и заводил новую.
function cache.forget_hub_slot(hub, index)
  local per_hub = state().hubs[hub.unit_number]
  if per_hub then
    per_hub[index] = nil
  end
end

--- Группа переписана целиком (перевод служебной секции на новое имя).
function cache.invalidate_group(hub, name)
  state().groups[group_key(hub, name)] = nil
end

--- Разбор метки — чистая функция имени группы, поэтому запоминается: имён
--- групп немного, а разбирать их приходилось бы на каждом проходе.
local parsed = {}

--- Имена групп, замеченные с последней зачистки. Кеши по имени группы —
--- `parsed` выше — по имени, `storage.cache.groups` — по силе и имени:
--- записи групп, которых не видно целый круг, принадлежат исчезнувшим
--- группам. Игрок удаляет секции и группы без события, которое мод слышит.
local seen_groups = {}
local seen_cache_groups = {}

function cache.tag_of(group)
  local tag = parsed[group]
  if tag == nil then
    tag = tags.parse(group) or false
    parsed[group] = tag
  end
  return tag or nil
end

--- Отметить группу видимой в текущем круге — вызывает survey снимка.
function cache.mark_group(hub, group)
  seen_groups[group] = true
  seen_cache_groups[group_key(hub, group)] = true
end

--- Раз в круг убирает записи исчезнувших групп из обоих кешей.
function cache.prune_groups()
  local c = state()
  for group in pairs(c.groups) do
    if not seen_cache_groups[group] then
      c.groups[group] = nil
    end
  end
  for group in pairs(parsed) do
    if not seen_groups[group] then
      parsed[group] = nil
    end
  end
  seen_groups = {}
  seen_cache_groups = {}
end

--- Кеши мёртвых хабов — сразу, не дожидаясь срока: sweep и миграция.
function cache.prune_hubs(hubs)
  local c = state()
  for unit_number in pairs(c.hubs) do
    if not hubs[unit_number] then
      c.hubs[unit_number] = nil
    end
  end
end

--- Новый проход: записи кеша стареют по его счётчику.
function cache.advance_pass()
  local c = state()
  c.pass = c.pass + 1
end

function cache.reset()
  storage.cache = nil
  parsed = {}
  seen_groups = {}
  seen_cache_groups = {}
end

return cache
