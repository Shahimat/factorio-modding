-- Снимок хаба: данные одного хаба, на которых решает домен — секции
-- с фильтрами, содержимое и «в пути». Только чтение, кеш фильтров общий
-- с контроллером. Первая фаза (survey) дешёвая: орбита и группы секций.
-- Вторая (fill) читает фильтры, содержимое и «в пути» только у хабов,
-- которым они нужны: с метками, со следом мода или на орбитах со складом.
-- Потребители: решатель, направленный склад и gui-модель (of_hub).

local item = require('prototypes.item')
local cache = require('prototypes.cache')
local platform_state = require('prototypes.platform_state')
local own_sections = require('prototypes.own_sections')
local depot = require('prototypes.depot')

local snapshot = {}

local function name_of(value)
  if value == nil then
    return nil
  end
  if type(value) == 'string' then
    return value
  end
  return value.name
end

local function count_into(map, entries)
  for _, entry in pairs(entries or {}) do
    local quality = name_of(entry.quality) or 'normal'
    local exact = item.key(entry.name, quality)
    local any = item.key(entry.name, nil)
    map[exact] = (map[exact] or 0) + entry.count
    map[any] = (map[any] or 0) + entry.count
  end
  return map
end

--- Первая фаза снимка: только то, что дёшево, — орбита и группы секций.
function snapshot.survey(platform)
  local hub = platform.hub
  local sections = hub.get_logistic_sections()
  own_sections.drop_foreign(sections, platform)
  local meta = {}
  local tagged = false
  local depots = {}
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and not own_sections.is_service(section.group) then
      local group = section.group
      cache.mark_group(hub, group)
      local tag = cache.tag_of(group)
      meta[#meta + 1] = { index = index, group = group, tag = tag, section = section }
      if tag then
        tagged = true
        if tag.kind == 'depot' then
          depots[#depots + 1] = tag
        end
      end
    end
  end
  return {
    platform = platform,
    hub = hub,
    sections_object = sections,
    meta = meta,
    tagged = tagged,
    depots = depots,
    known = platform_state.exists(platform.index),
    location = platform.space_location and platform.space_location.name or nil,
  }
end

--- Вторая фаза: фильтры, содержимое и «в пути». Фильтры секций без метки
--- читаются лишь на орбитах со складом: там по ним ищется ванильный груз
--- для транзита.
function snapshot.fill(snap, with_untagged)
  local state = platform_state.of(snap.platform)
  local own = own_sections.find(snap.sections_object, snap.platform)
  snap.state = state
  snap.own = own
  snap.sections = {}
  for _, entry in ipairs(snap.meta) do
    if not (own and own.index == entry.index) then
      local section = entry.section
      snap.sections[#snap.sections + 1] = {
        index = entry.index,
        group = entry.group,
        tag = entry.tag,
        -- Выключенная модом секция груза для решателя по-прежнему действует.
        active = section.active or depot.owned(section) or (entry.group ~= '' and state.released[entry.group] == true),
        multiplier = section.multiplier,
        filters = (entry.tag or with_untagged) and cache.filters(section, snap.hub, entry.index, entry.group) or {},
      }
    end
  end
  snap.contents = count_into({}, snap.hub.get_inventory(defines.inventory.hub_main).get_contents())
  snap.incoming = {}
  if #snap.depots > 0 then
    local point = snap.hub.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
    if point then
      count_into(snap.incoming, point.targeted_items_deliver)
    end
  end
end

--- Снимок одного хаба для панели и направленного склада: те же данные,
--- на которых решает решатель. Своя секция мода и служебные группы
--- не входят. Фильтры секций без метки нужны панели всегда: по ним
--- описывается ванильный груз на орбитах со складом, решатель их и так
--- игнорирует.
function snapshot.of_hub(hub, include_circuit)
  local platform = hub.surface.platform
  local sections = hub.get_logistic_sections()
  local saved = storage.platforms and platform and storage.platforms[platform.index]
  local released = saved and saved.released or {}
  local own = own_sections.find(sections, platform)
  local list = {}
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if (section.is_manual or include_circuit) and not own_sections.is_service(section.group) and not (own and own.index == index) then
      local group = section.group or ''
      -- Группа замечена в этом круге: её кеш фильтров переживёт зачистку
      -- исчезнувших групп, иначе каждое включение модалки читает их заново.
      cache.mark_group(hub, group)
      list[#list + 1] = {
        index = index,
        section = section,
        group = group,
        tag = cache.tag_of(group),
        -- Выключенная модом секция груза для решателя по-прежнему действует.
        active = section.active or depot.owned(section) or (group ~= '' and released[group] == true),
        managed = depot.owned(section),
        -- Ванильная галочка как есть: панели надо различать выключенную
        -- модом (held до отлёта) и выключенную игроком (inactive).
        vanilla_active = section.active,
        multiplier = section.multiplier,
        filters = cache.filters(section, hub, index, group),
      }
    end
  end
  local snap = {
    platform = platform,
    hub = hub,
    location = platform.space_location and platform.space_location.name or nil,
    sections = list,
    contents = count_into({}, hub.get_inventory(defines.inventory.hub_main).get_contents()),
    incoming = {},
    depot_conflicts = depot.conflicts(hub),
  }
  local point = hub.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
  if point then
    count_into(snap.incoming, point.targeted_items_deliver)
  end
  return snap
end

return snapshot
