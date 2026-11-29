-- Сущность «назначение» (в коде и реестре — filter) — крупный блок.
-- Логическое назначение платформы (имя, тип, места, источник, предметы с
-- минимумами) компилируется в статические секции, которые пишутся один раз —
-- при создании или изменении назначения либо общей группы; рантайм меняет
-- только их active:
--   req_<планета> — планетный запрос (источник planet, import_from этой
--                   планеты): по секции на планету приёма, потому что секция
--                   держит один фильтр на предмет (engine-space-platforms,
--                   V-14b); включена только над своей планетой, а на
--                   планете из обоих списков транспорта — лишь при недостаче;
--   hold          — замок от площадки (min 0, источник all): включён там, где
--                   площадке выдавать нельзя и запрос сам её не закрывает.
-- Получатель груза транспорта (sink, решение владельца 2026-11-28): планете —
-- площадке по её запросу; платформам — только капсулами мода, замок закрыт
-- площадке и на «Куда»; любому — и тому и другому (записи без поля).
-- Замок никогда не включён вместе с активным запросом того же предмета.
-- Флаг хаба providing_to_other_platforms у хаба с назначениями всегда
-- выключен: между платформами груз возит диспетчер капсулами
-- (prototypes/dispatcher.lua), а не ваниль.
-- Правила — specs/orbital-assignment-logic.md, устройство и решения —
-- entity orbital-logistics (assignment_scheme).
-- Имя и тип назначения живут в имени группы с зарезервированным префиксом —
-- это данные карты, они переживают чертёж; реестр написанного — в storage
-- с ре-дискавери по префиксу. Смена имени или типа переводит секции ролей
-- на новые имена групп на месте — сирот с прежними именами не остаётся;
-- роли прежних схем (pull, lock и общий req) снимаются при любой записи.
-- Предметы назначения набираются блоками (решение владельца 2026-11-24):
-- блок — либо встроенный список предметов, либо ссылка на ванильную
-- logistic-группу силы, которая не обязана быть подключена к хабу; у блока
-- есть включение. Предметы назначения — объединение активных блоков.
-- Инициализация ничего не удаляет: группы без префикса — кастом игрока.
-- Совместимость с легаси: платформы под реестром v2 пропускаются legacy-
-- контроллером и legacy-складами.
-- Чистая часть (compile, предикаты места, blocks_of, resolve, deficit)
-- покрыта юнит-тестами; игровая часть принимает решения чистых функций и
-- пишет секции ванильными средствами.

local vanilla_groups = require('prototypes.vanilla_groups')
local pods = require('prototypes.pods')
local item = require('prototypes.item')

local filters = {}

filters.PREFIX = '⚙ Orbital Logistics — v2 '
filters.KINDS = { reserve = true, transport = true, depot = true }
filters.SOURCES = { planet = true, platforms = true, any = true }
--- Получатель груза транспорта на «Куда» (решение владельца 2026-11-28):
--- планете — только площадке по её запросу; платформам — только капсулами
--- мода складу и платформам, от площадки груз закрыт замком; любому — и
--- тому и другому. Записи без поля (прежние сохранения) — «любому».
filters.SINKS = { planet = true, platforms = true, any = true }
filters.HOLD = 'hold'
filters.LEGACY_ROLES = { pull = true, lock = true, req = true }
--- Ставит диспетчер капсул при загрузке: платформа с изменёнными
--- назначениями переиндексируется сразу, проход диспетчера этого не делает.
filters.changed_hook = nil

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

local function sorted_names(set)
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

filters.sorted_names = sorted_names

--- Ключ роли секции планетного запроса — по планете приёма.
function filters.req_role(place)
  return 'req_' .. place
end

--- Роль секции: базовая ('req', 'hold' или прежняя) и планета запроса.
function filters.role_parts(role)
  local place = string.match(role, '^req_([%w_-]+)$')
  if place then
    return 'req', place
  end
  return role, nil
end

--- Группа-имя секции роли: одна секция назначения — одна группа (разные
--- роли несут разные фильтры, общая группа делит фильтры между хабами).
function filters.group_name(platform_index, filter, role)
  return filters.PREFIX .. 'p' .. platform_index .. ' f' .. filter.id .. ' '
    .. filter.kind .. ' ' .. role .. ' · ' .. (filter.name or '')
end

local PATTERN = '^⚙ Orbital Logistics — v2 p(%-?%d+) f(%-?%d+) (%a+) ([%w_-]+) · (.*)$'

--- Разбор имени группы v2: платформа, идентификатор, тип, роль секции
--- (base — 'req'/'hold'/прежняя, place — планета запроса) и имя назначения.
--- nil — группа не мода.
function filters.parse(group)
  if type(group) ~= 'string' then
    return nil
  end
  local platform_index, id, kind, role, name = string.match(group, PATTERN)
  if not platform_index or not filters.KINDS[kind] then
    return nil
  end
  local base, place = filters.role_parts(role)
  return {
    platform_index = tonumber(platform_index),
    id = tonumber(id),
    kind = kind,
    role = role,
    base = base,
    place = place,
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

--- Назначения этой платформы (таблица реестра, возможно пустая).
local function registry_entry(platform)
  local registry = managed()
  registry[platform.index] = registry[platform.index] or {
    next_id = 1, filters = {}, sections = {}, applied_location = false,
  }
  return registry[platform.index]
end

--- Есть ли на платформе назначения: легаси-слои пропускают такие хабы.
function filters.managed(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  return entry ~= nil and next(entry.filters) ~= nil
end

--- Блоки предметов назначения: ванильные группы фильтров со включением.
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
--- У блока без группы копируются и предметы (имя, качество, минимум,
--- позиция).
function filters.copy_blocks(filter)
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = block.group, active = block.active ~= false }
    if not block.group then
      local items = {}
      for position, entry in ipairs(block.items or {}) do
        items[position] = { name = entry.name, quality = item.quality_of(entry), min = entry.min, pos = entry.pos }
      end
      copy.items = items
    end
    blocks[index] = copy
  end
  return blocks
end

--- Предметы назначения — объединение активных блоков: встроенные предметы и
--- фильтры ванильных групп силы. Предмет одного качества в двух группах даёт
--- больший минимум — сеть удовлетворяет большему запросу; разные качества
--- одного предмета — разные предметы (решение владельца 2026-11-29).
--- Группы нет — блок пуст.
function filters.resolve(platform, filter)
  local merged, by_key = {}, {}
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
      local key = item.key_of(entry)
      local existing = by_key[key]
      if existing then
        existing.min = math.max(existing.min, min)
      else
        local copy = { name = entry.name, quality = item.quality_of(entry), min = min }
        by_key[key] = copy
        merged[#merged + 1] = copy
      end
    end
  end
  return merged
end

local function copy_input(filter)
  local items = {}
  for _, entry in ipairs(filter.items or {}) do
    items[#items + 1] = { name = entry.name, quality = item.quality_of(entry), min = entry.min, pos = entry.pos }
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
    from = from, to = to, source = filter.source, sink = filter.sink, proxy = filter.proxy,
    supply = filter.supply, items = items, blocks = filters.copy_blocks(filter),
  }
end

-- === Один предмет — одно назначение ===
-- Инвентарь хаба общий, у стопок нет метки назначения
-- (specs/orbital-assignment-logic.md): предмет, который есть в нескольких
-- назначениях платформы, остаётся за назначением с меньшим номером, в
-- остальных он не действует. Предмет, занятый другим назначением, в окне в
-- новое не добавляется. Предмет здесь — пара «имя + качество» (решение
-- владельца 2026-11-29): редкая и обычная плита живут в разных
-- назначениях. Ниже — чистые функции над снимками предметов (`resolved`:
-- номер назначения → его предметы после объединения блоков).

--- Предметы назначения `id` без чужих и карта «ключ предмета → номер
--- владельца» для чужих.
function filters.own_items(resolved, id)
  local own, duplicates = {}, {}
  for _, entry_item in ipairs(resolved[id] or {}) do
    local holder = filters.item_owner_of(resolved, item.key_of(entry_item), id)
    if holder and holder < id then
      duplicates[item.key_of(entry_item)] = holder
    else
      own[#own + 1] = entry_item
    end
  end
  return own, duplicates
end

--- Владелец предмета (ключ «имя|качество») среди других назначений —
--- наименьший номер или nil.
function filters.item_owner_of(resolved, key, except)
  local owner
  for other_id, items in pairs(resolved) do
    if other_id ~= except then
      for _, entry_item in ipairs(items) do
        if item.key_of(entry_item) == key and (not owner or other_id < owner) then
          owner = other_id
        end
      end
    end
  end
  return owner
end

--- Предметы списка, занятые назначением с меньшим номером: их в
--- назначение `id` не добавляют — окно предупреждает. Возвращает карту
--- «ключ предмета → номер владельца».
function filters.foreign_of(resolved, id, items)
  local foreign = {}
  for _, entry_item in ipairs(items or {}) do
    if entry_item.name then
      local key = item.key_of(entry_item)
      local holder = filters.item_owner_of(resolved, key, id)
      if holder and holder < id then
        foreign[key] = holder
      end
    end
  end
  return foreign
end

local function same_items(a, b)
  if #a ~= #(b or {}) then
    return false
  end
  for index, entry in ipairs(a) do
    local other = b[index]
    if not other or item.key_of(entry) ~= item.key_of(other) or other.min ~= entry.min then
      return false
    end
  end
  return true
end

local function same_map(a, b)
  a, b = a or {}, b or {}
  for name in pairs(a) do
    if b[name] ~= a[name] then
      return false
    end
  end
  for name in pairs(b) do
    if a[name] ~= b[name] then
      return false
    end
  end
  return true
end

--- Снимки предметов всех назначений платформы: номер → предметы после
--- объединения активных блоков (без разбиения по владельцам).
function filters.resolve_all(platform)
  local resolved = {}
  local entry = storage.v2 and storage.v2[platform.index]
  for id, filter in pairs(entry and entry.filters or {}) do
    resolved[id] = filters.resolve(platform, filter)
  end
  return resolved
end

--- Предметы списка, которые назначению `id` этой платформы брать нельзя.
function filters.foreign_items(platform, id, items)
  return filters.foreign_of(filters.resolve_all(platform), id, items)
end

--- Владелец предмета (ключ «имя|качество») на платформе среди всех
--- назначений — номер или nil.
function filters.item_owner(platform, key)
  return filters.item_owner_of(filters.resolve_all(platform), key, nil)
end

-- === Чистая часть: предикаты места и компиляция ===

--- Рабочая орбита склада: «Где», пустой список — любая орбита стоянки.
function filters.working(filter, location)
  if location == nil then
    return false
  end
  return next(filter.from) == nil or filter.from[location] == true
end

--- Приём с планеты разрешён на этом месте: у запаса и транспорта —
--- «Откуда» (пустой список — любая стоянка), у склада «с планеты» — рабочие
--- орбиты; склад «с платформ» с планеты не принимает.
function filters.takes_from_planet(filter, location)
  if location == nil then
    return false
  end
  if filter.kind == 'depot' then
    return filter.supply == 'platform' and filters.working(filter, location)
  end
  return next(filter.from) == nil or filter.from[location] == true
end

--- «Куда» транспорта разрешает это место: пустой «Куда» — любая планета
--- вне «Откуда».
local function at_destination(filter, location)
  if next(filter.to) == nil then
    return next(filter.from) == nil or filter.from[location] ~= true
  end
  return filter.to[location] == true
end

--- Получатель груза транспорта на «Куда»: запись без поля — «любому»,
--- поведение прежних сохранений не меняется.
function filters.sink_of(filter)
  return filters.SINKS[filter.sink] and filter.sink or 'any'
end

--- Выдача площадке разрешена на этом месте. Запас не отдаёт никогда; у
--- транспорта — «Куда» и получатель не «Платформам» (решение владельца
--- 2026-11-28: «Отдаём: Планете / Платформам / Любому»); у склада —
--- рабочие орбиты направления «с платформ».
function filters.gives_to_pad(filter, location)
  if location == nil or filter.kind == 'reserve' then
    return false
  end
  if filter.kind == 'depot' then
    return filter.supply == 'planet' and filters.working(filter, location)
  end
  return filters.sink_of(filter) ~= 'platforms' and at_destination(filter, location)
end

--- Назначение принимает груз с планеты ракетами.
function filters.planet_intake(filter)
  if filter.kind == 'depot' then
    return filter.supply == 'platform'
  end
  return filter.source == 'planet' or filter.source == 'any'
end

--- Назначение принимает груз с платформ капсулами: запас и транспорт с
--- источником «Платформы» или «Любой», склад — в обоих направлениях.
function filters.pod_intake(filter)
  if filter.kind == 'depot' then
    return true
  end
  return filter.source == 'platforms' or filter.source == 'any'
end

--- Приём капсулами разрешён на этом месте.
function filters.takes_pods(filter, location)
  if location == nil or not filters.pod_intake(filter) then
    return false
  end
  if filter.kind == 'depot' then
    return filters.working(filter, location)
  end
  return next(filter.from) == nil or filter.from[location] == true
end

--- Транспорт отдаёт груз здесь капсулами мода — складу, заборщику, другой
--- платформе (диспетчер): «Куда» и получатель не «Планете»; пустой «Куда» —
--- любая планета вне «Откуда».
function filters.transport_gives(filter, location)
  return filter.kind == 'transport' and location ~= nil
    and filters.sink_of(filter) ~= 'planet' and at_destination(filter, location)
end

--- Планеты приёма: «Откуда» (у склада — «Где») или все планеты карты, если
--- список пуст.
function filters.intake_planets(filter, planets)
  local names = sorted_names(filter.from)
  if #names > 0 then
    return names
  end
  return sorted_names(planets)
end

--- На планете из обоих списков транспорта планетный запрос включён только
--- при недостаче: площадка получает излишек над квотой (решение владельца
--- 2026-11-28).
function filters.needs_deficit(filter, location)
  return filters.planet_intake(filter)
    and filters.takes_from_planet(filter, location)
    and filters.gives_to_pad(filter, location)
end

--- Секция запроса планеты `place` включена, только когда платформа стоит
--- над этой планетой; на планете, где разрешена и выдача, — лишь при
--- недостаче.
function filters.req_active(filter, place, location, deficit)
  if location == nil or location ~= place then
    return false
  end
  if filters.gives_to_pad(filter, location) then
    return deficit == true
  end
  return true
end

--- Замок включён там, где площадке выдавать нельзя и запрос сам её не
--- закрывает; в перелёте — всегда. `collectors` — у заборщиков орбиты есть
--- недостача (склад «с платформ» с прокси держит груз до их насыщения).
function filters.hold_active(filter, location, collectors)
  if location == nil then
    return true
  end
  if collectors and filter.kind == 'depot' and filter.proxy and filters.working(filter, location) then
    return true
  end
  if filters.gives_to_pad(filter, location) then
    return false
  end
  return not (filters.planet_intake(filter) and filters.takes_from_planet(filter, location))
end

--- Замок нужен: у запаса и склада — всегда, у транспорта — только при
--- непустом «Куда» (при пустом «Куда» он не держит груз ни над одной
--- планетой).
function filters.hold_used(filter)
  return filter.kind ~= 'transport' or next(filter.to) ~= nil
end

--- Компиляция назначения в план статических секций — карта «ключ роли →
--- секция»: req_<планета> = { role, place, slots } на каждую планету приёма,
--- hold = { role, slots }. Слот запроса — предмет (имя, качество) с
--- минимумом и import_from планеты; слот замка — предмет с нулём. Секция
--- держит один фильтр на предмет, поэтому планеты приёма не делят одну
--- секцию.
--- `planets` — все планеты карты (множество имён) для пустого «Откуда».
function filters.compile(filter, planets)
  local items = filter.items or {}
  local plan = {}
  if #items == 0 then
    return plan
  end
  if filters.planet_intake(filter) then
    for _, place in ipairs(filters.intake_planets(filter, planets)) do
      local role = filters.req_role(place)
      local slots = {}
      for _, entry in ipairs(items) do
        slots[#slots + 1] = { name = entry.name, quality = item.quality_of(entry), min = entry.min or 0, import_from = place }
      end
      plan[role] = { role = role, place = place, slots = slots }
    end
  end
  if filters.hold_used(filter) then
    local slots = {}
    for _, entry in ipairs(items) do
      slots[#slots + 1] = { name = entry.name, quality = item.quality_of(entry), min = 0 }
    end
    plan[filters.HOLD] = { role = filters.HOLD, slots = slots }
  end
  return plan
end

--- Все планеты карты множеством имён прототипов: planet — это space_location
--- с map_gen_settings (поверхность не обязательна: ракете нужна, запросу
--- нет). game.planets на старте карты перечисляет не все планеты.
function filters.all_planets()
  local planets = {}
  if prototypes and prototypes.space_location then
    for name, prototype in pairs(prototypes.space_location) do
      if prototype.map_gen_settings ~= nil then
        planets[name] = true
      end
    end
  end
  return planets
end

--- Скомпилированный план записи реестра: считается один раз при правке и
--- хранится в записи (`compiled`), рантайм его только читает.
function filters.compiled(filter)
  if not filter.compiled then
    filter.compiled = filters.compile(filter, filters.all_planets())
  end
  return filter.compiled
end

--- Ключи ролей плана, которые реально пишутся на хаб. Секция без слотов
--- ничего не значит: пустое назначение живёт только в реестре.
function filters.written_roles(plan)
  local roles = {}
  for role, part in pairs(plan) do
    if #part.slots > 0 then
      roles[role] = true
    end
  end
  return roles
end

--- Что происходит с секцией каждой роли при правке назначения: 'write' —
--- роль пишется под прежним именем группы; 'move' — имя группы изменилось
--- (имя или тип), секция переезжает на месте; 'drop' — роль больше не
--- пишется либо относится к прежней схеме, секция снимается.
--- Чистая функция: решение принимают юнит-тесты, исполняет filters.set.
function filters.transition(previous, filter, platform_index)
  local moves = {}
  local before = previous and filters.written_roles(filters.compile(previous, filters.all_planets())) or {}
  local after = filters.written_roles(filters.compile(filter, filters.all_planets()))
  for _, role in ipairs(sorted_names(before)) do
    if not after[role] then
      moves[role] = 'drop'
    end
  end
  for _, role in ipairs(sorted_names(after)) do
    if before[role] and filters.group_name(platform_index, previous, role) ~= filters.group_name(platform_index, filter, role) then
      moves[role] = 'move'
    else
      moves[role] = 'write'
    end
  end
  for role in pairs(filters.LEGACY_ROLES) do
    moves[role] = 'drop'
  end
  return moves
end

--- Недостача назначения: сумма по предметам (минимум минус остаток и груз
--- в пути); остаток и груз в пути — карты «ключ предмета (имя|качество) →
--- число». Чистая функция.
function filters.deficit(filter, contents, incoming)
  local total = 0
  for _, entry in ipairs(filter.items or {}) do
    local key = item.key_of(entry)
    local have = (contents or {})[key] or 0
    local on_the_way = (incoming or {})[key] or 0
    total = total + math.max(0, (entry.min or 0) - have - on_the_way)
  end
  return total
end

-- === Игровая часть: запись секций, включение по месту, реестр ===

local function normalize(filter)
  filter.kind = filters.KINDS[filter.kind] and filter.kind or nil
  filter.source = filters.SOURCES[filter.source] and filter.source or 'planet'
  filter.name = filter.name or ''
  filter.from = filter.from or {}
  filter.to = filter.to or {}
  filter.items = filter.items or {}
  filter.proxy = filter.proxy == true
  filter.supply = filter.supply == 'planet' and 'planet' or 'platform'
  filter.sink = filters.sink_of(filter)
  filter.compiled = nil
  filter.broken = nil
  local blocks = {}
  for index, block in ipairs(filters.blocks_of(filter)) do
    local copy = { group = type(block.group) == 'string' and block.group ~= '' and block.group or nil, active = block.active ~= false }
    if not copy.group then
      copy.items = {}
      for _, entry in ipairs(block.items or {}) do
        copy.items[#copy.items + 1] = { name = entry.name, quality = item.quality_of(entry), min = math.max(0, math.floor(entry.min or 0)), pos = math.floor(entry.pos or 0) }
        if copy.items[#copy.items].pos < 1 then
          copy.items[#copy.items].pos = nil
        end
      end
    end
    blocks[index] = copy
  end
  filter.blocks = blocks
  for _, entry in ipairs(filter.items) do
    entry.quality = item.quality_of(entry)
    entry.min = math.max(0, math.floor(entry.min or 0))
  end
  return filter
end

--- Находит секцию роли на хабе по имени группы; секции, которые игрок
--- переставил в чужую группу, не считаются своими.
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

--- Секция роли по кешу ссылок записи реестра: ссылка живёт, пока секция на
--- месте; ушедшую (удалил игрок, переименовал группу) заменяет поиск.
local function role_section(hub, platform_index, filter, role, entry)
  local name = filters.group_name(platform_index, filter, role)
  entry.sections = entry.sections or {}
  local refs = entry.sections[filter.id] or {}
  local section = refs[role]
  if section and section.valid and section.group == name then
    return section
  end
  section = find_section(hub, name) or false
  refs[role] = section
  entry.sections[filter.id] = refs
  return section or nil
end

local function forget_sections(platform_index, id)
  local entry = storage.v2 and storage.v2[platform_index]
  if entry and entry.sections then
    entry.sections[id] = nil
  end
end

local function same_slots(part, section)
  local count = 0
  for slot_index, slot in pairs(section.filters) do
    count = count + 1
    local expected = part.slots[slot_index]
    local value = slot.value
    if expected == nil or value == nil or value.name ~= expected.name
      or (value.quality or item.NORMAL_QUALITY) ~= expected.quality
      or (slot.min or 0) ~= (expected.min or 0)
      or name_of(slot.import_from) ~= expected.import_from
      or (slot.request_from or 'planet') ~= (part.role == filters.HOLD and 'all' or 'planet') then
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
        value = { type = 'item', name = slot.name, quality = slot.quality, comparator = '=' },
        min = slot.min,
        request_from = part.role == filters.HOLD and 'all' or 'planet',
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

--- Снимает с хаба все секции назначения — любой роли и любой прежней
--- схемы: они узнаются по префиксу, платформе и идентификатору в имени.
local function remove_filter_sections(hub, platform_index, filter)
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do
    local section = sections.get_section(index)
    local parsed = filters.parse(section.group)
    if section.is_manual and parsed and parsed.platform_index == platform_index and parsed.id == filter.id then
      local group = section.group
      sections.remove_section(index)
      local left = hub.force.get_logistic_group(group)
      if left and #left.members == 0 then
        hub.force.delete_logistic_group(group)
      end
    end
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

--- Кеш хаба платформы: ссылка на сущность в записи реестра, действительна,
--- пока хаб жив; устаревшую заменяет чтение платформы. Чтения platform.hub
--- и space_location — обращения к API, а порция контроллера и диспетчер
--- касаются каждой платформы каждые 10 тиков. Удалённая платформа (она
--- остаётся в списке круга до зачистки) даёт nil.
function filters.hub_of(platform)
  if not platform.valid then
    return nil
  end
  local entry = storage.v2 and storage.v2[platform.index]
  local hub = entry and entry.hub
  if hub and hub.valid then
    return hub
  end
  hub = platform.hub
  if entry then
    entry.hub = hub
  end
  return hub
end

--- Последнее известное место платформы (nil — в перелёте): обновляется
--- событием смены состояния, правкой назначений и раз в круг.
function filters.location_of(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  return entry and entry.location or nil
end

--- Перечитать место платформы: смена места требует полного включения
--- секций заново.
function filters.locate(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return
  end
  local location = platform.space_location and platform.space_location.name or nil
  if entry.location ~= location or entry.applied_location == nil then
    entry.location = location
    entry.applied_location = false
  end
  filters.hub_of(platform)
end

--- Применяет назначения платформы по текущему месту: флаг хаба выключен,
--- секции включены по предикатам места. Секция пишется только по
--- изменению: повторная запись того же значения перерисовывает окно хаба и
--- закрывает открытый ванильный выбор предмета у секции игрока (behavior
--- orbital-hub-chooser-stays-open). На планете из обоих списков транспорта
--- запрос переключается по недостаче — остаток читается только у такого
--- назначения (pods.read: остаток и груз в пути по ключу «имя|качество»). Хаб и
--- место — из кеша записи (hub_of, location_of), обновляемого событиями.
function filters.apply(platform)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return
  end
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  if hub.providing_to_other_platforms then
    hub.providing_to_other_platforms = false
  end
  local location = entry.location
  local moved = entry.applied_location ~= location
  local contents, incoming = nil, nil
  for _, filter in pairs(entry.filters) do
    local plan = filters.compiled(filter)
    local shortage = filters.needs_deficit(filter, location)
    if moved or shortage then
      local deficit
      if shortage then
        if not contents then
          contents, incoming = pods.read(hub)
        end
        deficit = filters.deficit(filter, contents, incoming) > 0
      end
      for role, part in pairs(plan) do
        local section = role_section(hub, platform.index, filter, role, entry)
        if section then
          local active
          if role == filters.HOLD then
            active = filters.hold_active(filter, location, filter.collectors == true)
          else
            active = filters.req_active(filter, part.place, location, deficit)
          end
          if section.active ~= active then
            section.active = active
          end
        end
      end
    end
  end
  entry.applied_location = location
end

--- «Сначала заборщики» (диспетчер): у склада «с платформ» с прокси замок
--- стоит, пока у заборщиков орбиты есть недостача. Флаг хранится в записи
--- назначения и учитывается каждым включением по месту; меняется — секция
--- замка переключается сразу.
function filters.set_collectors(platform, filter, collectors)
  collectors = collectors == true
  if (filter.collectors == true) == collectors then
    return
  end
  filter.collectors = collectors or nil
  filters.apply_hold(platform, filter)
end

--- Пересчитать включение замка одного назначения по текущему месту.
function filters.apply_hold(platform, filter)
  local entry = storage.v2 and storage.v2[platform.index]
  local hub = filters.hub_of(platform)
  if not entry or not hub or not hub.valid or not filters.compiled(filter)[filters.HOLD] then
    return
  end
  local section = role_section(hub, platform.index, filter, filters.HOLD, entry)
  local active = filters.hold_active(filter, filters.location_of(platform), filter.collectors == true)
  if section and section.active ~= active then
    section.active = active
  end
end

--- Создаёт или обновляет назначение: реестр, пересборка секций, включение
--- по месту. Роли, исчезнувшие из плана (смена типа, направления, потеря
--- предметов или планеты приёма), снимаются по прежнему имени вместе с
--- опустевшими группами; при смене имени или типа секции переезжают на
--- новые имена групп на месте — решение filters.transition. Возвращает id.
--- Неверный тип — nil.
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
  filters.resync(platform, filter.id, previous)
  return filter.id
end

--- Пересобирает предметы всех назначений платформы: снимок активных блоков
--- и принадлежность предметов (один предмет — одно назначение). Пишет
--- изменившееся назначение; `id` — назначение, которое только что правили
--- (пишется всегда, с его прежней записью `previous` для перевода секций).
function filters.resync(platform, id, previous)
  local entry = storage.v2 and storage.v2[platform.index]
  if not entry then
    return
  end
  local resolved = filters.resolve_all(platform)
  for other_id, filter in pairs(entry.filters) do
    local items, duplicates = filters.own_items(resolved, other_id)
    local same = same_items(items, filter.items) and same_map(duplicates, filter.duplicates)
    filter.items, filter.duplicates = items, duplicates
    if not same or other_id == id then
      -- Предметы изменились: план секций пересчитывается.
      filter.compiled = nil
      filters.write(platform, filter, other_id == id and previous or nil)
    end
  end
end

--- Пишет назначение на хаб по его записи реестра (предметы — уже снимок
--- активных блоков): снимает роли, исчезнувшие из плана, переводит секции
--- на новые имена групп, пишет секции и применяет включение по месту.
--- `previous` — прежняя запись того же назначения или nil.
function filters.write(platform, filter, previous)
  local hub = filters.hub_of(platform)
  if not (hub and hub.valid) then
    return
  end
  filters.locate(platform)
  local plan = filters.compiled(filter)
  local moves = filters.transition(previous, filter, platform.index)
  for _, role in ipairs(sorted_names(moves)) do
    if moves[role] == 'drop' then
      remove_role_sections(hub, platform.index, previous or filter, role)
    elseif moves[role] == 'move' then
      move_role_section(hub, platform.index, previous, filter, role)
    end
  end
  local broken = nil
  for _, role in ipairs(sorted_names(plan)) do
    if not write_section(hub, platform.index, filter, plan[role]) then
      broken = broken or {}
      broken[role] = true
    end
  end
  -- Роль, для которой не хватило секций: назначение записано частично,
  -- панель показывает красную строку.
  filter.broken = broken
  forget_sections(platform.index, filter.id)
  -- Версия записи: диспетчер переиндексирует платформу по изменению.
  -- Секции переписаны: включение по месту пересчитывается целиком, даже
  -- если платформа не двигалась (секция пишется включённой).
  local entry = storage.v2[platform.index]
  if entry then
    entry.version = (entry.version or 0) + 1
    entry.applied_location = false
  end
  filters.apply(platform)
  -- Роли платформы на орбите могли измениться: диспетчер переиндексирует
  -- её сразу (prototypes/dispatcher.lua ставит свой обработчик при загрузке).
  if filters.changed_hook then
    filters.changed_hook(platform)
  end
end

--- Переписывает все назначения реестра на хабы по текущей схеме: миграция
--- после обновления мода или включения настройки — роли прежних схем
--- снимаются, новые пишутся и включаются по текущему месту.
function filters.rewrite_all()
  for index, entry in pairs(managed()) do
    local platform = nil
    for _, force in pairs(game.forces) do
      platform = force.platforms[index] or platform
    end
    if platform and platform.valid and platform.hub and platform.hub.valid then
      filters.locate(platform)
      filters.resync(platform)
      -- Секции пишутся всегда: после снятия (обновление мода, выключение
      -- настройки) их может не быть при неизменных предметах.
      for _, filter in pairs(entry.filters) do
        filters.write(platform, filter, nil)
      end
    end
    entry.taken_over = nil
  end
end

--- Ванильная группа изменилась у любого участника (правка слота): назначения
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
          filters.resync(platform)
          changed = true
        end
      end
    end
  end
  return changed
end

--- Правка слота у любого логистического участка: группа, на которую
--- ссылается назначение, изменилась. Собственные и служебные группы мода и
--- запись через временного участника (vanilla_groups.busy) не пересобирают.
--- Возвращает true, если какое-то назначение пересобрано.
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

--- Удаляет назначение: секции, пустые группы и запись реестра. Диспетчер
--- узнаёт об этом сразу: со старыми ролями хаб не должен оставаться
--- поставщиком орбиты.
function filters.remove(platform, id)
  local entry = storage.v2 and storage.v2[platform.index]
  local filter = entry and entry.filters[id]
  if not filter then
    return
  end
  if platform.hub and platform.hub.valid then
    remove_filter_sections(platform.hub, platform.index, filter)
  end
  forget_sections(platform.index, id)
  entry.filters[id] = nil
  entry.version = (entry.version or 0) + 1
  entry.applied_location = false
  if next(entry.filters) == nil then
    -- Назначений не осталось: хаб вернётся к легаси-слоям, и перехват при
    -- новом назначении выполняется заново.
    entry.taken_over = nil
  end
  if filters.changed_hook then
    filters.changed_hook(platform)
  end
end

--- Убирает всё, что v2 поставил на платформы, — путь перед удалением мода.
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
  -- Реестр назначений остаётся: после включения настройки секции пишутся
  -- заново по нему (controller.on_setting_changed → migrate → pass).
  -- Снимаются только ссылки на секции и состояние включения.
  for _, entry in pairs(managed()) do
    entry.sections = {}
    entry.applied_location = false
    for _, filter in pairs(entry.filters) do
      filter.collectors = nil
      filter.broken = nil
    end
  end
end

--- Восстанавливает предметы и места назначения из секции группы: места —
--- по import_from слотов. Запись реестра точнее секций: при обновлении
--- мода её поля не теряются.
local function rediscover_items(platform_index, group)
  for _, force in pairs(game.forces) do
    local platform = force.platforms[platform_index]
    if platform and platform.valid and platform.hub and platform.hub.valid then
      local section = find_section(platform.hub, group)
      if section then
        local items, from = {}, {}
        for _, slot in pairs(section.filters) do
          local value = slot.value
          if value and value.name then
            items[#items + 1] = { name = value.name, quality = item.quality_of(value), min = slot.min or 0 }
            local import_from = name_of(slot.import_from)
            if import_from then
              from[import_from] = true
            end
          end
        end
        table.sort(items, function(a, b) return item.key_of(a) < item.key_of(b) end)
        return items, from
      end
    end
  end
  return {}, {}
end

--- Миграции: ре-дискавери по префиксу (имя группы — данные карты) и
--- зачистка записей удалённых платформ. Ничего не удаляет: группы без
--- префикса не трогаются; группы с префиксом без записи реестра
--- восстанавливают запись по имени. Предметы берутся из секций запроса
--- (места — объединение их планет); у назначения без запроса — из замка с
--- нулевыми квотами: данные карты квот платформенного приёма не несут.
--- Источник «Любой» и флаги секциями не переносятся: восстановленное без
--- запроса назначение получает источник «Платформы», с запросом — «Планеты».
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
  local found, order, next_ids = {}, {}, {}
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      local parsed = filters.parse(group)
      if parsed then
        local key = parsed.platform_index .. '/' .. parsed.id
        local record = found[key]
        if not record then
          record = { parsed = parsed, from = {}, req = nil, hold = nil }
          found[key] = record
          order[#order + 1] = key
        end
        local items, from = rediscover_items(parsed.platform_index, group)
        if parsed.base == 'req' then
          for name in pairs(from) do
            record.from[name] = true
          end
          record.req = record.req or items
        elseif parsed.base == filters.HOLD then
          record.hold = record.hold or items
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
      entry.filters[record.parsed.id] = normalize({
        id = record.parsed.id, name = record.parsed.name, kind = record.parsed.kind,
        items = record.req or record.hold or {}, from = record.from,
        source = record.req and 'planet' or 'platforms',
        supply = record.req and 'platform' or 'planet',
      })
    end
    if entry.next_id < (next_ids[record.parsed.platform_index] or 0) then
      entry.next_id = next_ids[record.parsed.platform_index]
    end
  end
  for index, entry in pairs(registry) do
    if next(entry.filters) == nil then
      registry[index] = nil
    else
      entry.applied_location = false
      entry.taken_over = nil
    end
  end
end

return filters
