-- Ванильные logistic-группы силы — источник предметов фильтра v2 (решение
-- владельца 2026-11-24: механика чисто ванильная). Группа живёт в силе и не
-- обязана быть подключена к хабу: LuaForce.create_logistic_group создаёт её
-- без участников, фильтры читаются прямо у группы, группа переживает уход
-- последнего участника (факты движка — engine-ui-simulations). Запись —
-- через временного участника на хабе платформы: add_section, запись
-- фильтров, remove_section в одном вызове. Правка участника меняет фильтры
-- группы для всех, как в окне хаба. Чистые части (предметы группы,
-- уникальное имя) покрыты юнит-тестами.
-- Пока идёт запись, `busy` просит обработчик слотов не пересобирать фильтры
-- по событиям промежуточных состояний.

local vanilla_groups = {}

local item = require('prototypes.item')

vanilla_groups.busy = false
vanilla_groups.DEFAULT_NAME = 'Group'

--- Предметы из фильтров ванильной секции или группы: имя, качество (у
--- фильтра без качества — обычное) и минимум, позиция — номер слота;
--- порядок — по слотам.
function vanilla_groups.items(filters)
  local items = {}
  for slot, filter in pairs(filters or {}) do
    local value = filter.value
    if value and value.name and (value.type == nil or value.type == 'item') then
      items[#items + 1] = { name = value.name, quality = item.quality_of(value), min = math.max(0, math.floor(filter.min or 0)), pos = slot }
    end
  end
  table.sort(items, function(a, b) return a.pos < b.pos end)
  return items
end

--- Уникальное имя группы по заготовке: «Заготовка», «Заготовка 2», …
function vanilla_groups.unique_name(taken, base)
  local name = type(base) == 'string' and base or ''
  if name == '' then
    name = vanilla_groups.DEFAULT_NAME
  end
  if not taken[name] then
    return name
  end
  local serial = 2
  while taken[name .. ' ' .. serial] do
    serial = serial + 1
  end
  return name .. ' ' .. serial
end

--- Имена групп силы множеством.
function vanilla_groups.taken(force)
  local taken = {}
  for _, name in pairs(force.get_logistic_groups()) do
    taken[name] = true
  end
  return taken
end

--- Отсортированные имена групп силы.
function vanilla_groups.names(force)
  local names = {}
  for _, name in pairs(force.get_logistic_groups()) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

--- Предметы группы силы; nil — группы нет.
function vanilla_groups.read(force, name)
  local group = force.get_logistic_group(name)
  if not group then
    return nil
  end
  return vanilla_groups.items(group.filters)
end

--- Записывает предметы группы — создаёт группу, если её нет, — через
--- временного выключенного участника на хабе. false — на хабе не хватило
--- секций.
function vanilla_groups.write(hub, name, items)
  local force = hub.force
  local created = force.get_logistic_group(name) == nil
  if created then
    force.create_logistic_group(name)
  end
  vanilla_groups.busy = true
  local sections = hub.get_logistic_sections()
  local member = sections.add_section(name)
  local written = false
  if member then
    member.active = false
    local slots = {}
    for index, entry in ipairs(items) do
      slots[entry.pos or index] = {
        value = { type = 'item', name = entry.name, quality = item.quality_of(entry), comparator = '=' },
        min = entry.min or 0,
      }
    end
    member.filters = slots
    sections.remove_section(member.index)
    written = true
  end
  vanilla_groups.busy = false
  if not written and created then
    -- Пустую группу, которую не удалось наполнить, не бросаем в списке силы.
    force.delete_logistic_group(name)
  end
  return written
end

--- Новая группа с предметами; имя — уникальное по списку групп силы.
--- Возвращает имя или nil, если записать не удалось.
function vanilla_groups.create(platform, base, items)
  local force = platform.hub.force
  local name = vanilla_groups.unique_name(vanilla_groups.taken(force), base)
  if not vanilla_groups.write(platform.hub, name, items) then
    return nil
  end
  return name
end

--- Переименовывает группу: фильтры переносятся в новую группу, все
--- участники силы переходят на новое имя, старая группа удаляется. false —
--- новое имя занято или старой группы нет.
function vanilla_groups.rename(platform, old, new)
  local force = platform.hub.force
  if old == new then
    return true
  end
  local group = force.get_logistic_group(old)
  if not group or force.get_logistic_group(new) then
    return false
  end
  local members = {}
  for _, member in pairs(group.members) do
    members[#members + 1] = member
  end
  force.create_logistic_group(new)
  vanilla_groups.busy = true
  local host = #members > 0 and members[1].owner or platform.hub
  local sections = host.get_logistic_sections()
  local copy = sections.add_section(new)
  if copy then
    copy.active = false
    copy.filters = group.filters
    sections.remove_section(copy.index)
  end
  vanilla_groups.busy = false
  for _, member in ipairs(members) do
    if member.valid then
      pcall(function() member.group = new end)
    end
  end
  force.delete_logistic_group(old)
  return true
end

return vanilla_groups
