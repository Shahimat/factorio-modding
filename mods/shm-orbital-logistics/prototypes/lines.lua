-- [FROZEN 2026-11-19] Supply-lines entity is frozen by the owner: nothing
-- calls sync/attach/create anymore, `storage.lines` data of old saves is
-- left untouched and the knowledge stays in the orbital-logistics entity.
-- Revival is a separate round; keep this entity self-contained.
-- Линия снабжения — одна сущность крупным блоком. Правила (чистая, покрыта
-- юнит-тестами): шапка из предметов и участники с ролями, имя группы на
-- каждое сочетание роли и источников. Синхронизация (игровая): хранение,
-- участники и перевод ванильных групп — линия держит группу на каждое
-- сочетание, подключает её секцией к участникам с их множителем и пишет
-- фильтры шапки; одна запись в секцию группы расходится по всем участникам.

local tags = require('prototypes.tags')

local lines = {}

-- === Правила (чистая) ===

lines.SEPARATOR = ' · '
lines.ROLES = { 'receive', 'depot', 'cargo', 'reserve' }
lines.SOURCES = { 'planet', 'platforms', 'all' }

--- Метка роли участника; у получателя метки нет — это обычный запрос.
function lines.tag_of(participant)
  if participant.role == 'receive' then
    return nil
  end
  return tags.from_choice(participant.role, participant.places)
end

function lines.prefix(line_name)
  return line_name .. lines.SEPARATOR
end

function lines.owns(line_name, group)
  local prefix = lines.prefix(line_name)
  return string.sub(group or '', 1, #prefix) == prefix
end

--- Имя группы участника: линия, откуда и с какого источника, метка роли.
--- Площадке источники не нужны — у неё одна группа на линию.
function lines.group_name(line_name, participant)
  if participant.kind == 'pad' then
    return lines.prefix(line_name) .. 'pad'
  end
  local name = lines.prefix(line_name) .. (participant.import_from or 'any') .. '/' .. (participant.request_from or 'planet')
  local text = tags.format(lines.tag_of(participant))
  if text then
    name = name .. ' ' .. text
  end
  return name
end

--- Фильтры группы участника по шапке линии. Пустые и нулевые строки шапки
--- пропускаются.
function lines.filters(line, participant)
  local filters = {}
  for _, item in ipairs(line.items) do
    if item.name and (item.count or 0) > 0 then
      local filter = { name = item.name, quality = item.quality or 'normal', min = item.count }
      if participant.kind ~= 'pad' then
        filter.import_from = participant.import_from
        filter.request_from = participant.request_from or 'planet'
      end
      filters[#filters + 1] = filter
    end
  end
  return filters
end

--- Множитель из текста поля: положительное число, иначе nil.
function lines.multiplier(text)
  local value = tonumber(text)
  if value == nil or value <= 0 then
    return nil
  end
  return value
end

-- === Синхронизация (игровая) ===

--- storage.lines[индекс силы] = { next_id, by_id = { [id] = линия } }
--- линия = { id, name, items = { { name, quality, count } },
---   participants = { { entity, kind = 'hub' | 'pad', role, places, import_from, request_from, multiplier } },
---   groups = { [имя группы] = true } — имена, которые линия вела на прошлой синхронизации }
local function book(force)
  storage.lines = storage.lines or {}
  local entry = storage.lines[force.index]
  if not entry then
    entry = { next_id = 1, by_id = {} }
    storage.lines[force.index] = entry
  end
  return entry
end

function lines.list(force)
  local list = {}
  for _, line in pairs(book(force).by_id) do
    list[#list + 1] = line
  end
  table.sort(list, function(a, b)
    return a.id < b.id
  end)
  return list
end

function lines.get(force, id)
  return book(force).by_id[id]
end

local function name_taken(force, name, except)
  for _, line in pairs(book(force).by_id) do
    if line.name == name and line ~= except then
      return true
    end
  end
  return false
end

local function valid_name(name)
  return name ~= nil and name ~= '' and not string.find(name, lines.SEPARATOR, 1, true)
end

function lines.create(force, name)
  name = name and string.gsub(name, '^%s*(.-)%s*$', '%1') or ''
  if not valid_name(name) then
    return nil, 'bad-name'
  end
  if name_taken(force, name) then
    return nil, 'name-taken'
  end
  local entry = book(force)
  local line = { id = entry.next_id, name = name, items = {}, participants = {}, groups = {} }
  entry.by_id[line.id] = line
  entry.next_id = entry.next_id + 1
  return line
end

local function sections_of(entity)
  return entity and entity.valid and entity.get_logistic_sections() or nil
end

--- Известные линии имена групп: памятка прошлой синхронизации плюс точные
--- имена по текущим участникам. Прежние имена нужны, чтобы снять с
--- участников секции, оставшиеся от старой роли или старого имени линии.
local function known_groups(line)
  local known = {}
  for name in pairs(line.groups or {}) do
    known[name] = true
  end
  for _, participant in ipairs(line.participants) do
    known[lines.group_name(line.name, participant)] = true
  end
  return known
end

--- Снимает с сущности все секции этой линии, кроме `keep`. Секция линии —
--- только та, чья группа точь-в-точь входит в известные имена линии;
--- префикс — дополнительный признак, чтобы не пострадала ручная секция
--- участника с чужим именем, совпадающим лишь префиксом.
local function strip(entity, line_name, keep, known)
  local sections = sections_of(entity)
  if not sections then
    return
  end
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    if section.is_manual
        and section.group ~= keep
        and known[section.group]
        and lines.owns(line_name, section.group) then
      sections.remove_section(index)
    end
  end
end

--- Есть ли участник линии на этой сущности?
local function owns_entity(line, entity)
  for _, participant in ipairs(line.participants) do
    if participant.entity and participant.entity.valid and participant.entity == entity then
      return true
    end
  end
  return false
end

--- У группы есть живые члены вне участников линии — её имя занял кто-то
--- чужой, и удаление группы молча затёрло бы его секции. Мёртвые члены
--- удалению не мешают.
local function has_foreign_members(force, line, name)
  local info = force.get_logistic_group(name)
  if not info then
    return false
  end
  for _, member in ipairs(info.members) do
    if member.valid and not owns_entity(line, member.owner) then
      return true
    end
  end
  return false
end

--- Удаляет группы силы этой линии, кроме `keep`, оставляя группы с чужими
--- членами.
local function delete_groups(force, line, keep, known)
  for _, group in pairs(force.get_logistic_groups()) do
    if lines.owns(line.name, group) and known[group] and not (keep and keep[group])
        and not has_foreign_members(force, line, group) then
      force.delete_logistic_group(group)
    end
  end
end

function lines.delete(force, line)
  local known = known_groups(line)
  for _, participant in ipairs(line.participants) do
    strip(participant.entity, line.name, nil, known)
  end
  delete_groups(force, line, nil, known)
  book(force).by_id[line.id] = nil
end

function lines.rename(force, line, name)
  name = name and string.gsub(name, '^%s*(.-)%s*$', '%1') or ''
  if not valid_name(name) then
    return false, 'bad-name'
  end
  if name_taken(force, name, line) then
    return false, 'name-taken'
  end
  local known = known_groups(line)
  for _, participant in ipairs(line.participants) do
    strip(participant.entity, line.name, nil, known)
  end
  delete_groups(force, line, nil, known)
  line.name = name
  lines.sync(force, line)
  return true
end

--- Участник по умолчанию: хаб — получатель с платформ своей орбиты, площадка —
--- получатель на планете. Роль и источники меняются в окне линий.
function lines.attach(force, line, entity)
  for _, participant in ipairs(line.participants) do
    if participant.entity == entity then
      return participant
    end
  end
  local participant
  if entity.type == 'cargo-landing-pad' then
    participant = { entity = entity, kind = 'pad', role = 'receive', places = '', multiplier = 1 }
  else
    local platform = entity.surface.platform
    local location = platform and platform.space_location and platform.space_location.name or nil
    participant = {
      entity = entity,
      kind = 'hub',
      role = 'receive',
      places = '',
      import_from = location,
      request_from = 'platforms',
      multiplier = 1,
    }
  end
  line.participants[#line.participants + 1] = participant
  lines.sync(force, line)
  return participant
end

function lines.detach(force, line, index)
  local participant = line.participants[index]
  if not participant then
    return
  end
  strip(participant.entity, line.name, nil, known_groups(line))
  table.remove(line.participants, index)
  lines.sync(force, line)
end

local function write_filters(section, filters)
  for slot = section.filters_count, 1, -1 do
    section.clear_slot(slot)
  end
  for slot, filter in ipairs(filters) do
    section.set_slot(slot, {
      value = { type = 'item', name = filter.name, quality = filter.quality, comparator = '=' },
      min = filter.min,
      import_from = filter.import_from,
      request_from = filter.request_from,
    })
  end
end

--- Приводит ванильные группы и секции участников к линии: у каждого участника
--- ровно одна секция линии с нужной группой и множителем, в каждой группе —
--- фильтры шапки, лишние группы линии удалены. Пропавшие сущности выбывают.
function lines.sync(force, line)
  local alive = {}
  for _, participant in ipairs(line.participants) do
    if participant.entity and participant.entity.valid then
      alive[#alive + 1] = participant
    end
  end
  line.participants = alive

  local known = known_groups(line)
  local written = {}
  for _, participant in ipairs(line.participants) do
    local name = lines.group_name(line.name, participant)
    strip(participant.entity, line.name, name, known)
    local sections = sections_of(participant.entity)
    local section = nil
    for index = 1, sections.sections_count do
      local candidate = sections.get_section(index)
      if candidate.is_manual and candidate.group == name then
        section = candidate
        break
      end
    end
    if not section then
      section = sections.add_section(name)
    end
    if section then
      section.multiplier = participant.multiplier or 1
      if not written[name] then
        write_filters(section, lines.filters(line, participant))
        written[name] = true
      end
    end
  end
  delete_groups(force, line, written, known)
  line.groups = written
end

--- Линии, где участвует сущность, — для панели у её окна.
function lines.of_entity(force, entity)
  local found = {}
  for _, line in ipairs(lines.list(force)) do
    for index, participant in ipairs(line.participants) do
      if participant.entity == entity then
        found[#found + 1] = { line = line, index = index }
      end
    end
  end
  return found
end

return lines
