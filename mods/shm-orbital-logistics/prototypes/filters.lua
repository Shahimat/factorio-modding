-- Сущность «фильтр v2» — крупный блок. Логический фильтр платформы
-- (имя, тип, места, источник, предметы с минимумами) компилируется в секции
-- шаблона: планетный запрос (req), платформенный запрос (pull) и замок
-- (lock); роли секций и их фильтры — прежняя тумблерная схема, которая
-- уходит при переносе на правила specs/orbital-assignment-logic.md
-- (обмен между платформами капсулами мода, с планетой — штатной логистикой).
-- Имя и тип фильтра живут в имени группы с зарезервированным префиксом —
-- это данные карты, они переживают чертёж; реестр написанного — в storage
-- с ре-дискавери по префиксу. Смена имени или типа переводит секции ролей
-- на новые имена групп на месте — сирот с прежними именами не остаётся.
-- Предметы фильтра набираются блоками (решение владельца 2026-11-24): блок —
-- либо встроенный список предметов, либо ссылка на ванильную
-- logistic-группу силы, которая не обязана быть подключена к хабу; у блока
-- есть включение. Предметы фильтра — объединение активных блоков.
-- Инициализация ничего не удаляет: группы без
-- префикса — кастом игрока, они не читаются и не пишутся.
-- Совместимость с легаси: платформы под реестром v2 пропускаются legacy-
-- контроллером и legacy-складами (решение по умолчанию, unresolved до
-- игрового прогона раунда v2).
-- Чистая часть (compile, phase, blocks_of, resolve) покрыта юнит-тестами;
-- игровая часть принимает решения чистых функций и пишет секции ванильными
-- средствами.

local vanilla_groups = require('prototypes.vanilla_groups')

local filters = {}

filters.PREFIX = '⚙ Orbital Logistics — v2 '
filters.KINDS = { reserve = true, transport = true, depot = true }
filters.SOURCES = { planet = true, platforms = true, any = true }

local ROLES = { 'req', 'pull', 'lock' }

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

--- Группа-имя секции роли: одна секция фильтра — одна группа (разные роли
--- несут разные фильтры, общая группа делит фильтры между хабами).
function filters.group_name(platform_index, filter, role)
  return filters.PREFIX .. 'p' .. platform_index .. ' f' .. filter.id .. ' '
    .. filter.kind .. ' ' .. role .. ' · ' .. (filter.name or '')
end

local PATTERN = '^⚙ Orbital Logistics — v2 p(%-?%d+) f(%-?%d+) (%a+) (%a+) · (.*)$'

--- Разбор имени группы v2: платформа, идентификатор фильтра, тип, роль
--- секции и имя фильтра. nil — группа не мода.
function filters.parse(group)
  if type(group) ~= 'string' then
    return nil
  end
  local platform_index, id, kind, role, name = string.match(group, PATTERN)
  if not platform_index or not filters.KINDS[kind] then
    return nil
  end
  return {
    platform_index = tonumber(platform_index),
    id = tonumber(id),
    kind = kind,
    role = role,
    name = name,
  }
end

--- Служебная ли группа для легаси-слоёв: v2-группы не читаются и не
--- пишутся legacy-контроллером, складами и панелью секций.
function filters.is_service(group)
  return type(group) == 'string' and string.sub(group, 1, #filters.PREFIX) == filters.PREFIX
end

local function managed()
  storage.v2 = storage.v2 or {}
  return storage.v2
end

--- Фильтры v2 этой платформы (таблица реестра, возможно пустая).
local function registry_entry(platform)
  local registry = managed()
  registry[platform.index] = registry[platform.index] or { next_id = 1, filters = {} }
  return registry[platform.index]
end

--- Есть ли на платформе фильтры v2: легаси-слои пропускают такие хабы.
function filters.managed(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  return entry ~= nil and next(entry.filters) ~= nil
end

--- Блоки предметов фильтра: ванильные группы фильтров со включением.
--- Запись без блоков (старые сохранения, ре-дискавери) — один встроенный
--- блок с её предметами.
function filters.blocks_of(filter)
  if filter.blocks then
    return filter.blocks
  end
  return { { group = nil, active = true, items = filter.items or {} } }
end

--- Копия блоков: реестру принадлежат свои таблицы, вход (например,
--- замороженные props gui-панели) копируется, normalize не мутирует чужое.
--- У блока без группы копируются и предметы.
function filters.copy_blocks(filter)
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = block.group, active = block.active ~= false }
    if not block.group then
      local items = {}
      for position, entry in ipairs(block.items or {}) do
        items[position] = { name = entry.name, min = entry.min, pos = entry.pos }
      end
      copy.items = items
    end
    blocks[index] = copy
  end
  return blocks
end

--- Предметы фильтра — объединение активных блоков: встроенные предметы и
--- фильтры ванильных групп силы. Предмет в двух группах даёт больший
--- минимум — сеть удовлетворяет большему запросу. Группы нет — блок пуст.
function filters.resolve(platform, filter)
  local merged, by_name = {}, {}
  for _, block in ipairs(filters.blocks_of(filter)) do
    local items = {}
    if block.active ~= false then
      if block.group then
        local hub = platform.hub
        items = hub and hub.valid and vanilla_groups.read(hub.force, block.group) or {}
      else
        items = block.items or {}
      end
    end
    for _, entry in ipairs(items) do
      local min = math.max(0, math.floor(entry.min or 0))
      local existing = by_name[entry.name]
      if existing then
        existing.min = math.max(existing.min, min)
      else
        local copy = { name = entry.name, min = min }
        by_name[entry.name] = copy
        merged[#merged + 1] = copy
      end
    end
  end
  return merged
end

local function copy_input(filter)
  local items = {}
  for _, entry in ipairs(filter.items or {}) do
    items[#items + 1] = { name = entry.name, min = entry.min, pos = entry.pos }
  end
  local from, to = {}, {}
  for name in pairs(filter.from or {}) do
    from[name] = true
  end
  for name in pairs(filter.to or {}) do
    to[name] = true
  end
  return {
    id = filter.id, name = filter.name, kind = filter.kind,
    from = from, to = to, source = filter.source, proxy = filter.proxy,
    supply = filter.supply, items = items, blocks = filters.copy_blocks(filter),
  }
end

-- === Чистая компиляция ===

--- Слоты предметного запроса: по слоту на предмет, для планетных запросов —
--- по слоту на сочетание предмета и планеты; пустой список мест — запрос с
--- любой планеты (без import_from).
local function request_slots(items, places)
  local slots = {}
  for _, entry in ipairs(items) do
    if places == nil or next(places) == nil then
      slots[#slots + 1] = { name = entry.name, min = entry.min or 0 }
    else
      local names = {}
      for name in pairs(places) do
        names[#names + 1] = name
      end
      table.sort(names)
      for _, name in ipairs(names) do
        slots[#slots + 1] = { name = entry.name, min = entry.min or 0, import_from = name }
      end
    end
  end
  return slots
end

local function lock_slots(items)
  local slots = {}
  for _, entry in ipairs(items) do
    slots[#slots + 1] = { name = entry.name, min = 0 }
  end
  return slots
end

--- Компиляция фильтра в план секций. Роли: req — планетный запрос (всегда
--- включён, V-01a); pull — платформенный запрос (фаза на орбите, V-01b);
--- lock — замок (запрещает отдачу платформам и планете, V-11).
--- Формат плана: { { role, slots, phase } }, phase: 'always' | 'docked'
--- | 'hold' — решение о включённости принимает phase() по позиции.
function filters.compile(filter)
  local items = filter.items or {}
  local plan = {}
  local source = filters.SOURCES[filter.source] and filter.source or 'planet'
  local planet_intake = source == 'planet' or source == 'any'
  local platform_intake = source == 'platforms' or source == 'any'
  if filter.kind == 'reserve' then
    if planet_intake then
      plan[#plan + 1] = { role = 'req', slots = request_slots(items, filter.from), phase = 'always' }
    end
    if platform_intake then
      plan[#plan + 1] = { role = 'pull', slots = request_slots(items), phase = 'docked' }
    end
    plan[#plan + 1] = { role = 'lock', slots = lock_slots(items), phase = 'always' }
  elseif filter.kind == 'transport' then
    if planet_intake and platform_intake then
      -- «Любой источник»: один запрос all, ваниль складывает его с прочими.
      local slots = request_slots(items)
      for _, slot in ipairs(slots) do
        slot.source = 'all'
      end
      plan[#plan + 1] = { role = 'req', slots = slots, phase = 'always', all = true }
    elseif planet_intake then
      plan[#plan + 1] = { role = 'req', slots = request_slots(items, filter.from), phase = 'always' }
    elseif platform_intake then
      plan[#plan + 1] = { role = 'pull', slots = request_slots(items), phase = 'docked' }
    end
    plan[#plan + 1] = { role = 'lock', slots = lock_slots(items), phase = 'hold' }
  elseif filter.kind == 'depot' then
    if filter.supply == 'planet' then
      -- down: приём с платформ до цели; площадка запрашивает вниз сама,
      -- сброс на планету работает без фильтров на хабе (V-04).
      plan[#plan + 1] = { role = 'pull', slots = request_slots(items), phase = 'docked' }
    else
      -- up: пополнение с планеты + замок запаса; proxy — только разрешение
      -- платформам забирать, входящих поставок он не запрещает.
      plan[#plan + 1] = { role = 'req', slots = request_slots(items, filter.from), phase = 'always' }
      plan[#plan + 1] = { role = 'lock', slots = lock_slots(items), phase = 'always' }
    end
  end
  return plan
end

--- Роли плана, которые реально пишутся на хаб. Секция без слотов ничего
--- не значит: пустой фильтр живёт только в реестре, пока в нём нет предметов.
function filters.written_roles(plan)
  local roles = {}
  for _, part in ipairs(plan) do
    if #part.slots > 0 then
      roles[part.role] = true
    end
  end
  return roles
end

--- Что происходит с секцией каждой роли при правке фильтра: 'write' —
--- роль пишется под прежним именем группы; 'move' — роль пишется, но имя
--- группы изменилось (имя или тип фильтра), секция переезжает на месте;
--- 'drop' — роль больше не пишется, секция снимается по прежнему имени;
--- nil — роли не было и нет. Чистая функция: решение принимают юнит-тесты,
--- исполняет filters.set.
function filters.transition(previous, filter, platform_index)
  local moves = {}
  local before = previous and filters.written_roles(filters.compile(previous)) or {}
  local after = filters.written_roles(filters.compile(filter))
  for _, role in ipairs(ROLES) do
    if after[role] then
      if before[role] and filters.group_name(platform_index, previous, role) ~= filters.group_name(platform_index, filter, role) then
        moves[role] = 'move'
      else
        moves[role] = 'write'
      end
    elseif before[role] then
      moves[role] = 'drop'
    end
  end
  return moves
end

--- Фазовое решение по позиции: role и фильтр → active и import_from.
--- В полёте (location == nil) платформенный запрос закрыт; на орбите он
--- тянет с платформ этой орбиты (import_from = место). Замок транспорта
--- держит груз вне назначения: «Куда» пуст — держит над планетами
--- «Откуда», иначе — вне планет «Куда».
function filters.phase(filter, role, location)
  if role == 'pull' then
    return location ~= nil, location
  end
  if role == 'lock' and filter.kind == 'transport' then
    if filter.to == nil or next(filter.to) == nil then
      -- «Куда» пуст: отдача везде, кроме планет «Откуда» — над ними замок.
      local at_source = filter.from ~= nil and location ~= nil and filter.from[location] == true
      return at_source, location
    end
    local at_destination = filter.to ~= nil and location ~= nil and filter.to[location] == true
    return not at_destination, location
  end
  return true, location
end

-- === Игровая часть: запись секций, фазы, реестр ===

local function normalize(filter)
  filter.kind = filters.KINDS[filter.kind] and filter.kind or nil
  filter.source = filters.SOURCES[filter.source] and filter.source or 'planet'
  filter.name = filter.name or ''
  filter.from = filter.from or {}
  filter.to = filter.to or {}
  filter.items = filter.items or {}
  filter.proxy = filter.proxy == true
  filter.supply = filter.supply == 'planet' and 'planet' or 'platform'
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = type(block.group) == 'string' and block.group ~= '' and block.group or nil, active = block.active ~= false }
    if not copy.group then
      copy.items = {}
      for _, entry in ipairs(block.items or {}) do
        copy.items[#copy.items + 1] = { name = entry.name, min = math.max(0, math.floor(entry.min or 0)), pos = math.floor(entry.pos or 0) }
        if copy.items[#copy.items].pos < 1 then
          copy.items[#copy.items].pos = nil
        end
      end
    end
    blocks[index] = copy
  end
  filter.blocks = blocks
  -- `items` — снимок активных блоков для компиляции, доски и статуса;
  -- восстанавливается resolve при каждой записи фильтра.
  for _, entry in ipairs(filter.items) do
    entry.min = math.max(0, math.floor(entry.min or 0))
  end
  return filter
end

--- Находит секцию роли фильтра на хабе по имени группы; секции, которые
--- игрок переставил в чужую группу, не считаются своими.
local function find_section(hub, group)
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if section.is_manual and section.group == group then
      return section, sections, index
    end
  end
  return nil, sections
end

local function expected_source(part)
  return part.all and 'all' or (part.role == 'pull' and 'platforms' or 'planet')
end

local function same_slots(part, section)
  local count = 0
  for slot_index, slot in pairs(section.filters) do
    count = count + 1
    local expected = part.slots[slot_index]
    local value = slot.value
    if expected == nil or value == nil or value.name ~= expected.name
      or (slot.min or 0) ~= (expected.min or 0)
      or name_of(slot.import_from) ~= expected.import_from
      or (slot.request_from or 'planet') ~= expected_source(part) then
      return false
    end
  end
  return count == #part.slots
end

local function write_section(hub, platform_index, filter, part)
  local group = filters.group_name(platform_index, filter, part.role)
  local section = find_section(hub, group)
  if not section then
    section = hub.get_logistic_sections().add_section(group)
    if not section then
      return nil
    end
  end
  section.active = true
  if not same_slots(part, section) then
    for slot_index = section.filters_count, 1, -1 do
      section.clear_slot(slot_index)
    end
    for slot_index, slot in ipairs(part.slots) do
      section.set_slot(slot_index, {
        value = { type = 'item', name = slot.name, quality = 'normal', comparator = '=' },
        min = slot.min,
        request_from = part.all and 'all' or (part.role == 'pull' and 'platforms' or 'planet'),
        import_from = slot.import_from,
      })
    end
  end
  return section
end

local function remove_role_sections(hub, platform_index, filter, role)
  local group = filters.group_name(platform_index, filter, role)
  local section, sections, index = find_section(hub, group)
  if section then
    sections.remove_section(index)
  end
  local group_entity = hub.force.get_logistic_group(group)
  if group_entity and #group_entity.members == 0 then
    hub.force.delete_logistic_group(group)
  end
end

local function remove_filter_sections(hub, platform_index, filter)
  for _, role in ipairs(ROLES) do
    remove_role_sections(hub, platform_index, filter, role)
  end
end

--- Переводит секцию роли на новое имя группы с сохранением слотов, порядка
--- и выключений: API не переименовывает группу, но секции можно перевести
--- присваиванием LuaLogisticSection.group. Занятое новое имя (секция-сирота
--- или чужая секция) не затирается: своя секция снимается, роль запишется
--- в существующую.
local function move_role_section(hub, platform_index, previous, filter, role)
  local old_group = filters.group_name(platform_index, previous, role)
  local section, sections = find_section(hub, old_group)
  if not section then
    return
  end
  local new_group = filters.group_name(platform_index, filter, role)
  if hub.force.get_logistic_group(new_group) then
    sections.remove_section(section.index)
  else
    section.group = new_group
  end
  local left = hub.force.get_logistic_group(old_group)
  if left and #left.members == 0 then
    hub.force.delete_logistic_group(old_group)
  end
end

--- Применяет фазовые решения одной платформы: активности и import_from
--- секций по текущей позиции. Платформенный запрос import_from держит
--- текущую орбиту — переворот active и место обновляются одним проходом.
function filters.apply(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry or platform.hub == nil or not platform.hub.valid then
    return
  end
  local location = platform.space_location and platform.space_location.name or nil
  for _, filter in pairs(entry.filters) do
    for _, part in ipairs(filters.compile(filter)) do
      local section = find_section(platform.hub, filters.group_name(platform.index, filter, part.role))
      if section then
        local active, import_from = filters.phase(filter, part.role, location)
        -- Секция пишется только по изменению: повторная запись того же
        -- значения каждые круг перерисовывает окно хаба и закрывает открытый
        -- ванильный выбор предмета у секции игрока (behavior
        -- orbital-hub-chooser-stays-open).
        if section.active ~= active then
          section.active = active
        end
        if part.role == 'pull' then
          for slot_index, slot in pairs(section.filters) do
            if slot.value and name_of(slot.import_from) ~= import_from then
              section.set_slot(slot_index, {
                value = slot.value, min = slot.min, max = slot.max,
                minimum_delivery_count = slot.minimum_delivery_count,
                request_from = slot.request_from, import_from = import_from,
              })
            end
          end
        end
      end
    end
    -- Proxy: доступность склада транспортникам — ванильный флаг хаба.
    if filter.kind == 'depot' and platform.hub.providing_to_other_platforms ~= filter.proxy then
      platform.hub.providing_to_other_platforms = filter.proxy
    end
  end
end

--- Создаёт или обновляет фильтр: реестр, пересборка секций, фазы. Роли,
--- исчезнувшие из плана (смена типа, направления или потеря предметов),
--- снимаются по прежнему имени вместе с опустевшими группами; при смене
--- имени или типа секции переезжают на новые имена групп на месте — решение
--- filters.transition. Возвращает id. Неверный тип — nil.
function filters.set(platform, input)
  if not filters.KINDS[input.kind] then
    return nil
  end
  local filter = copy_input(input)
  local entry = registry_entry(platform)
  filter.id = filter.id or entry.next_id
  if filter.id >= entry.next_id then
    entry.next_id = filter.id + 1
  end
  local previous = entry.filters[filter.id]
  entry.filters[filter.id] = normalize(filter)
  filter = entry.filters[filter.id]
  filter.items = filters.resolve(platform, filter)
  filters.write(platform, filter, previous)
  return filter.id
end

--- Пишет фильтр на хаб по его записи реестра (предметы — уже снимок
--- активных блоков): снимает роли, исчезнувшие из плана, переводит секции
--- на новые имена групп, пишет секции и применяет фазы. `previous` —
--- прежняя запись того же фильтра или nil (запись без смены имени).
function filters.write(platform, filter, previous)
  local broken = nil
  if platform.hub and platform.hub.valid then
    local plan = filters.compile(filter)
    local roles = filters.written_roles(plan)
    local moves = filters.transition(previous, filter, platform.index)
    for _, role in ipairs(ROLES) do
      if moves[role] == 'drop' then
        remove_role_sections(platform.hub, platform.index, previous, role)
      elseif moves[role] == 'move' then
        move_role_section(platform.hub, platform.index, previous, filter, role)
      end
    end
    for _, part in ipairs(plan) do
      if roles[part.role] and not write_section(platform.hub, platform.index, filter, part) then
        broken = broken or {}
        broken[part.role] = true
      end
    end
    -- Роль, для которой не хватило секций: фильтр записан частично, панель
    -- показывает красную строку.
    filter.broken = broken
    filters.apply(platform)
  end
end

--- Ванильная группа изменилась у любого участника (правка слота): фильтры
--- всех платформ силы со ссылкой на неё пересобираются и переписываются.
function filters.refresh_group(force, group)
  local changed = false
  for _, platform in pairs(force.platforms) do
    local entry = storage.v2 and storage.v2[platform.index]
    if entry and platform.valid and platform.hub and platform.hub.valid then
      for _, filter in pairs(entry.filters) do
        local linked = false
        for _, block in ipairs(filters.blocks_of(filter)) do
          linked = linked or block.group == group
        end
        if linked then
          filter.items = filters.resolve(platform, filter)
          filters.write(platform, filter, nil)
          changed = true
        end
      end
    end
  end
  return changed
end

--- Правка слота у любого логистического участка: группа, на которую
--- ссылается фильтр v2, изменилась. Собственные и служебные группы мода и
--- запись через временного участника (vanilla_groups.busy) не пересобирают.
--- Возвращает true, если какой-то фильтр пересобран.
function filters.on_group_changed(event)
  if vanilla_groups.busy then
    return false
  end
  local section = event.section
  if not (section and section.valid) or section.group == '' then
    return false
  end
  local group = section.group
  if filters.is_service(group) or string.sub(group, 1, 3) == '⚙' then
    return false
  end
  local owner = section.owner
  if owner and owner.valid and owner.force then
    return filters.refresh_group(owner.force, group)
  end
  return false
end

--- Удаляет фильтр: секции, пустые группы и запись реестра.
function filters.remove(platform, id)
  local entry = storage.v2 and storage.v2[platform.index]
  local filter = entry and entry.filters[id]
  if not filter then
    return
  end
  if platform.hub and platform.hub.valid then
    for _, role in ipairs(ROLES) do
      remove_role_sections(platform.hub, platform.index, filter, role)
    end
  end
  entry.filters[id] = nil
end

--- Убирает всё, что v2 поставил на платформы, — путь перед удалением мода
--- и реакция на выключение настройки.
function filters.release_all()
  for index, entry in pairs(managed()) do
    local platform = nil
    for _, force in pairs(game.forces) do
      platform = force.platforms[index] or platform
    end
    if platform and platform.valid and platform.hub and platform.hub.valid then
      for _, filter in pairs(entry.filters) do
        remove_filter_sections(platform.hub, index, filter)
      end
      platform.hub.providing_to_other_platforms = true
    end
  end
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      if filters.is_service(group) then
        force.delete_logistic_group(group)
      end
    end
  end
  storage.v2 = {}
end

--- Восстанавливает предметы фильтра из живой количественной секции группы:
--- ре-дискавери читает данные карты, а не придумывает пустой фильтр.
--- Источник — request_from слота: all означает «любой источник».
local function rediscover_items(platform_index, group)
  for _, force in pairs(game.forces) do
    local platform = force.platforms[platform_index]
    if platform and platform.valid and platform.hub and platform.hub.valid then
      local section = find_section(platform.hub, group)
      if section then
        local items, from, source = {}, {}, nil
        for _, slot in pairs(section.filters) do
          local value = slot.value
          if value and value.name then
            items[#items + 1] = { name = value.name, min = slot.min or 0 }
            local import_from = name_of(slot.import_from)
            if import_from then
              from[import_from] = true
            end
            if slot.request_from == 'all' then
              source = 'any'
            end
          end
        end
        table.sort(items, function(a, b) return a.name < b.name end)
        return items, from, source
      end
    end
  end
  return {}, {}, nil
end

--- Миграции: ре-дискавери по префиксу (имя группы — данные карты) и
--- зачистка записей удалённых платформ. Ничего не удаляет: группы без
--- префикса не трогаются; группы с префиксом без записи реестра
--- восстанавливают запись по имени. Роли одного фильтра собираются вместе:
--- предметы берутся из количественной группы (req/pull), замок кандидатом
--- не является — его нули не должны обнулять квоты.
function filters.migrate()
  local registry = managed()
  local alive = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      alive[platform.index] = true
      registry_entry(platform)
    end
  end
  for index in pairs(registry) do
    if not alive[index] then
      registry[index] = nil
    end
  end
  local found = {}
  local order = {}
  local next_ids = {}
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      local parsed = filters.parse(group)
      if parsed then
        local key = parsed.platform_index .. '/' .. parsed.id
        local record = found[key]
        if not record then
          record = { parsed = parsed, roles = {}, items = {}, from = {}, source = nil }
          found[key] = record
          order[#order + 1] = key
        end
        record.roles[parsed.role] = true
        if parsed.role ~= 'lock' then
          local items, from, source = rediscover_items(parsed.platform_index, group)
          if next(items) ~= nil and next(record.items) == nil then
            record.items = items
            record.from = from
            record.source = source
          end
        end
        if record.parsed.id >= (next_ids[record.parsed.platform_index] or 0) then
          next_ids[record.parsed.platform_index] = record.parsed.id + 1
        end
      end
    end
  end
  for _, key in ipairs(order) do
    local record = found[key]
    local entry = registry_entry({ index = record.parsed.platform_index })
    if not entry.filters[record.parsed.id] then
      local source = record.source or (record.roles.pull and 'platforms' or 'planet')
      entry.filters[record.parsed.id] = normalize({
        id = record.parsed.id, name = record.parsed.name, kind = record.parsed.kind,
        items = record.items, from = record.from, source = source,
        supply = record.roles.pull and 'planet' or 'platform',
      })
    end
    if entry.next_id < (next_ids[record.parsed.platform_index] or 0) then
      entry.next_id = next_ids[record.parsed.platform_index]
    end
  end
  -- Пустые записи платформ без фильтров не нужны.
  for index, entry in pairs(registry) do
    if next(entry.filters) == nil then
      registry[index] = nil
    end
  end
end

return filters
