-- Служебная секция мода на хабе: замки и транзит по решению решателя.
-- Живёт в своей группе с уникальным на платформу именем
-- `⚙ Orbital Logistics — auto #<индекс платформы>`: в окне хаба она
-- подписана, а не выглядит безымянной секцией с нулевыми фильтрами, и
-- не становится общей с другими хабами. Имя — данные карты, а не текст
-- интерфейса, поэтому английское. Мод узнаёт свою секцию по этому имени;
-- канон владения служебными группами — здесь. Чужая служебная группа,
-- назначенная игроком на другой хаб, и лишние копии своей снимаются.

local item = require('prototypes.item')
local own_section = require('prototypes.own_section')
local cache = require('prototypes.cache')
local depot = require('prototypes.depot')
local filters = require('prototypes.filters')

local own_sections = {}

own_sections.PREFIX = '⚙ Orbital Logistics — auto #'

function own_sections.name_for(platform)
  return own_sections.PREFIX .. platform.index
end

--- Служебная ли группа: авто-группа мода, блок направленного склада или
--- фильтр v2 — легаси-слои такие группы не читают и не пишут.
function own_sections.is_service(group)
  local prefix = own_sections.PREFIX
  return group ~= nil and (string.sub(group, 1, #prefix) == prefix or depot.is_service(group) or filters.is_service(group))
end

--- Своя секция — по имени служебной группы этой платформы.
function own_sections.find(sections, platform)
  local name = own_sections.name_for(platform)
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == name then
      return section
    end
  end
  return nil
end

--- Убирает с хаба чужие служебные группы (назначенные игроком вручную) и
--- лишние копии своей: служебная группа принадлежит одной платформе.
function own_sections.drop_foreign(sections, platform)
  local mine = own_sections.name_for(platform)
  local seen = false
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if section.is_manual and string.sub(section.group, 1, #own_sections.PREFIX) == own_sections.PREFIX then
      if section.group ~= mine or seen then
        sections.remove_section(index)
      else
        seen = true
      end
    end
  end
end

local function delete_group(force, name)
  local group = force.get_logistic_group(name)
  if group and #group.members == 0 then
    force.delete_logistic_group(name)
  end
end

--- Убирает с хаба свою служебную секцию легаси — замки и транзит старого
--- решателя — когда хаб перехватывает схема v2. Секции фильтров v2 остаются.
function own_sections.drop_own(sections, platform)
  local own = own_sections.find(sections, platform)
  if own then
    sections.remove_section(own.index)
    delete_group(platform.force, own_sections.name_for(platform))
  end
end

--- Записывает решение решателя в служебную секцию хаба. Держать нечего —
--- секция уходит и с хаба, и из списка групп силы.
function own_sections.write(snap, desired)
  local hub = snap.hub
  local sections = hub.get_logistic_sections()
  local state = snap.state
  local own = snap.own
  local name = own_sections.name_for(snap.platform)
  if #desired == 0 then
    if own then
      sections.remove_section(own.index)
      delete_group(hub.force, name)
    end
    state.own = nil
    state.written = nil
    return
  end
  if own and not own.active then
    own.active = true
  end
  if own and own_section.same(cache.filters(own, hub, own.index, own.group), desired) then
    return
  end
  if not own then
    own = sections.add_section(name)
    if not own then
      return
    end
  end
  state.own = own.index
  for slot_index = own.filters_count, 1, -1 do
    own.clear_slot(slot_index)
  end
  for slot_index, filter in ipairs(desired) do
    local item_name, quality = item.split(filter.key)
    own.set_slot(slot_index, {
      value = { type = 'item', name = item_name, quality = quality, comparator = quality and '=' or nil },
      min = filter.min,
      request_from = filter.request_from,
      import_from = filter.import_from,
    })
  end
  state.written = cache.read(own)
  cache.invalidate_group(hub, name)
end

--- Снимает с хаба все служебные секции — путь перед удалением мода.
function own_sections.remove_from_hub(hub)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if section.is_manual and own_sections.is_service(section.group) then
      sections.remove_section(index)
    end
  end
end

--- Удаляет служебные группы всех сил из списка групп, чтобы список
--- не засорялся (вызывается выключением мода).
function own_sections.delete_groups_all_forces()
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      if own_sections.is_service(group) then
        force.delete_logistic_group(group)
      end
    end
  end
end

return own_sections
