-- Domain application path of the detail area: the v2 filters of one
-- platform. Game-coupled on purpose: the feat layer owns domain actions;
-- components call these from their action handlers, never from render.
--
-- Every edit is applied and shown in the tick of the click: the edit goes
-- to the registry (the source of truth) and the gui model is rebuilt right
-- away, through the hook the model module installs at load. require inside
-- an event handler is forbidden in simulations, hence the hooks.
--
-- Items live in blocks of a filter: an inline list or a link to a vanilla
-- logistic group of the force (prototypes/vanilla_groups). A board edit of
-- a linked block writes the group itself, through a temporary member
-- section on the hub.

local controller = require('prototypes.controller')
local filters = require('prototypes.filters')
local vanilla_groups = require('prototypes.vanilla_groups')
local board_layout = require('src.gui.modal.shared.board_layout')

local FOCUS_TTL = 10
local SERVICE_MARK = '⚙ Orbital Logistics'

local apply = {}

--- Проводится модулем модели при загрузке: пересобрать снимок силы сейчас.
apply.refresh_force = nil

--- Проводится модулем движка при загрузке: элемент по имени в окне игрока —
--- чтобы поставить фокус в поле, появившееся после клика.
apply.find_element = nil

--- Проводятся модулем движка при загрузке: всплывающие окна игрока — окно
--- количества (feat/amount_gui) и окно «Изменить логистическую группу»
--- (feat/group_gui) — открыть с пропсами, закрыть оба, найти открытое.
apply.mount_amount = nil
apply.mount_group = nil
apply.unmount_amount = nil
apply.popup_element = nil

-- Очередь фокуса: player index -> { { name = ..., tick = ... } }. Поле имени
-- появляется только после клика по карандашу, поэтому фокус ставится на
-- следующем тике, когда элемент уже создан.
local focus_queue = {}

local function platform_of(player, index)
  if index == nil then
    return nil
  end
  local platform = player.force.platforms[index]
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    return platform
  end
  return nil
end

local function refresh_model(player)
  if apply.refresh_force then
    apply.refresh_force(player.force.name)
  end
end

local function write_filter(platform, filter)
  filters.set(platform, filter)
  controller.take_over(platform)
end

local function registry_filter(platform_index, id)
  local entry = storage.v2 and storage.v2[platform_index]
  return entry and entry.filters[id] or nil
end

--- Запись блока фильтра по индексу.
local function block_of(platform_index, id, index)
  local filter = registry_filter(platform_index, id)
  if not filter or type(index) ~= 'number' then
    return nil, nil
  end
  return filter, filters.blocks_of(filter)[index]
end

--- Предметы блока сейчас: встроенный блок хранит их сам, блок с ванильной
--- группой читает её фильтры (группы нет — пусто).
function apply.block_items(platform, block)
  if block.group then
    return vanilla_groups.read(platform.hub.force, block.group) or {}
  end
  return block.items or {}
end

--- Создаёт пустой фильтр v2 с именем по умолчанию: данные карты, поэтому имя
--- нейтральное английское, как у служебной группы мода. Один встроенный
--- блок без предметов. Первый фильтр передаёт хаб схеме v2 — перехват
--- снимает легаси-состояние платформы.
function apply.filter_add(player, platform_index)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  local entry = storage.v2 and storage.v2[platform.index]
  local n = entry and entry.next_id or 1
  write_filter(platform, {
    name = 'Assignment ' .. n, kind = 'reserve', source = 'planet',
    blocks = { { group = nil, active = true, items = {} } },
  })
  refresh_model(player)
end

--- Правка фильтра: патч накладывается на запись реестра, а не на снимок
--- панели — два действия в одном тике не затирают друг друга. Поля с false
--- требуют явной проверки на nil.
function apply.filter_patch(player, platform_index, id, patch)
  local platform = platform_of(player, platform_index)
  local filter = platform and registry_filter(platform.index, id)
  if not filter then
    return
  end
  write_filter(platform, {
    id = id,
    name = patch.name ~= nil and patch.name or filter.name,
    kind = patch.kind ~= nil and patch.kind or filter.kind,
    from = patch.from ~= nil and patch.from or filter.from,
    to = patch.to ~= nil and patch.to or filter.to,
    source = patch.source ~= nil and patch.source or filter.source,
    sink = patch.sink ~= nil and patch.sink or filter.sink,
    proxy = patch.proxy ~= nil and patch.proxy or filter.proxy,
    supply = patch.supply ~= nil and patch.supply or filter.supply,
    items = patch.items ~= nil and patch.items or filter.items,
    blocks = patch.blocks ~= nil and patch.blocks or filters.copy_blocks(filter),
  })
  refresh_model(player)
end

--- Удаляет фильтр: секции, пустые группы и запись реестра. Ванильные
--- группы, на которые ссылались его блоки, остаются в силе.
function apply.filter_remove(player, platform_index, id)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  filters.remove(platform, id)
  refresh_model(player)
end

--- Игрок набрал имя — применяется на каждой букве, как и минимум на доске.
function apply.name_typed(player_index, platform_index, id, text)
  apply.filter_patch(game.get_player(player_index), platform_index, id, { name = text })
end

--- Идентификатор фильтра события: тег элемента (v2filter) либо ключ
--- дочернего компонента, начинающийся с роли и идентификатора ("v2from2").
function apply.filter_id(event, role)
  local tags = event.element and event.element.tags
  if tags and tags.v2filter then
    return tags.v2filter
  end
  if event.source then
    return tonumber(string.match(event.source, '^' .. role .. '(%d+)'))
  end
  return nil
end

--- Правка из события панели. `role` — префикс ключа дочернего компонента,
--- пустая строка — у элемента самого компонента (тег v2filter).
function apply.event_patch(player, platform_index, event, role, changes)
  local id = apply.filter_id(event, role)
  if id ~= nil then
    apply.filter_patch(player, platform_index, id, changes)
  end
end

--- Выбранные пикером места — множеством имён.
function apply.place_set(event)
  local set = {}
  for _, name in ipairs(event.payload.selected) do
    set[name] = true
  end
  return set
end

--- Предметы доски из её события: строки без имени пропускаются; качество
--- записи переносится (без поля — обычное).
function apply.board_items(event)
  local items = {}
  for _, entry in ipairs(event.payload.items) do
    if entry.name then
      items[#items + 1] = board_layout.copy_entry(entry, entry.pos)
    end
  end
  return items
end

--- Новые предметы блока: встроенный блок хранит их в реестре, блок с
--- ванильной группой пишет их в группу через временного участника на хабе.
--- Один предмет — одно назначение (specs/orbital-assignment-logic.md):
--- предмет, занятый другим назначением платформы, не добавляется — панель
--- предупреждает красной строкой. true — записано.
function apply.board_set(player, platform_index, id, index, items)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block) then
    return false
  end
  if apply.reject_foreign(player, platform, id, items) then
    return false
  end
  if block.group then
    if not vanilla_groups.write(platform.hub, block.group, items) then
      return false
    end
  else
    block.items = items
  end
  apply.filter_patch(player, platform_index, id, {})
  return true
end

--- Предметы, занятые другим назначением платформы, в это назначение не
--- идут: запись предупреждения и пересборка модели. true — отказано.
function apply.reject_foreign(player, platform, id, items)
  local foreign = filters.foreign_items(platform, id, items)
  local key, holder = next(foreign)
  if not key then
    return false
  end
  storage.v2_notices = storage.v2_notices or {}
  local force = storage.v2_notices[player.force.name] or {}
  force[platform.index] = force[platform.index] or {}
  force[platform.index][id] = { item = key, other = holder, tick = game.tick }
  storage.v2_notices[player.force.name] = force
  refresh_model(player)
  return true
end

--- Перенос предмета на доске блока с позиции `from` на `to` (перетаскивание
--- с зажатой кнопкой): раскладка читается из блока, а не из снимка панели.
--- true — предмет переставлен.
function apply.board_move(player, platform_index, id, index, from, to)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local moved = platform and block and board_layout.move(apply.block_items(platform, block), from, to) or nil
  if not moved then
    return false
  end
  apply.board_set(player, platform_index, id, index, moved)
  return true
end

--- Выбор предмета в пустом слоте: пара «предмет + качество» ложится на слот
--- с нулём, и окно количества открывается сразу — как пристыкованная полоса
--- числа в окне выбора игры (решение владельца 2026-11-28). Качество
--- приходит от выбора игры; nil — обычное (решение владельца 2026-11-29:
--- фильтры любого качества). `cursor` — экранная точка нажатия на слот, окно
--- встаёт под ней. Пара, занятая другим назначением платформы, не
--- добавляется — окно не открывается.
function apply.board_pick(player, platform_index, id, index, name, quality, pos, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block) then
    return
  end
  local added = board_layout.add(apply.block_items(platform, block), name, quality, 0, pos)
  if not added then
    return
  end
  apply.board_set(player, platform_index, id, index, added)
  apply.open_amount(player, platform_index, id, index, pos, cursor)
end

--- Новое качество предмета на позиции слота — из окна количества. Такая же
--- пара на другом слоте этого блока не пишется; пара, занятая другим
--- назначением платформы, не пишется — панель предупреждает. true —
--- качество записано.
function apply.board_quality(player, platform_index, id, index, pos, quality)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.set_quality(apply.block_items(platform, block), pos, quality) or nil
  if not updated then
    return false
  end
  return apply.board_set(player, platform_index, id, index, updated)
end

--- Другой предмет (имя, качество) на позиции слота — из ячейки окна
--- количества. true — записано; false — пара та же, лежит на другом слоте
--- блока или занята другим назначением платформы.
function apply.board_swap(player, platform_index, id, index, pos, name, quality)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.replace(apply.block_items(platform, block), pos, name, quality) or nil
  if not updated then
    return false
  end
  return apply.board_set(player, platform_index, id, index, updated)
end

--- Новый минимум предмета на позиции слота — окно количества.
function apply.board_min(player_index, platform_index, id, index, pos, value)
  local player = game.get_player(player_index)
  local platform = player and platform_of(player, platform_index) or nil
  local _, block = block_of(platform_index, id, index)
  local updated = platform and block and board_layout.set_min(apply.block_items(platform, block), pos, value) or nil
  if updated then
    apply.board_set(player, platform_index, id, index, updated)
  end
end

--- Окно количества предмета на слоте: предмет с качеством, текущий минимум,
--- размер стака (ползунок идёт стопками) и экранная точка клика — окно
--- встаёт рядом со слотом.
function apply.open_amount(player, platform_index, id, index, pos, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block and apply.mount_amount) then
    return
  end
  local items = apply.block_items(platform, block)
  local entry = items[board_layout.slots(items).placed[pos] or 0]
  if not entry then
    return
  end
  local prototype = prototypes.item[entry.name]
  apply.mount_amount(player.index, {
    player = player.index, platform = platform_index, filter = id, block = index, pos = pos,
    item = entry.name, quality = entry.quality, value = entry.min or 0, stack = prototype and prototype.stack_size or 100,
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
end

--- Закрыть всплывающее окно игрока (количество или группа).
function apply.close_amount(player_index)
  if apply.unmount_amount then
    apply.unmount_amount(player_index)
  end
end

--- Клик вне всплывающего окна закрывает его; клик внутри — действие окна.
function apply.click_outside_popup(player_index, element)
  if not apply.popup_element then
    return
  end
  local frame = apply.popup_element(player_index)
  if not frame then
    return
  end
  local node = element
  while node and node.valid do
    if node == frame then
      return
    end
    node = node.parent
  end
  apply.close_amount(player_index)
end

--- Ещё одна группа в назначении: безымянная, пустая, включённая. Групп может
--- быть сколько угодно; пустые остаются, пока их не снимут урной.
function apply.block_add(player, platform_index, id)
  local filter = registry_filter(platform_index, id)
  if not filter then
    return
  end
  local blocks = filters.copy_blocks(filter)
  blocks[#blocks + 1] = { group = nil, active = true, items = {} }
  apply.filter_patch(player, platform_index, id, { blocks = blocks })
end

--- Убрать группу из назначения урной — любую, включая последнюю и пустую:
--- назначение остаётся без групп, кнопка «Добавить группу» — на месте.
--- Ванильная группа, на которую ссылался блок, остаётся в силе.
function apply.block_remove(player, platform_index, id, index)
  local filter = registry_filter(platform_index, id)
  if not filter or type(index) ~= 'number' then
    return
  end
  local blocks = filters.copy_blocks(filter)
  table.remove(blocks, index)
  apply.filter_patch(player, platform_index, id, { blocks = blocks })
end

--- Включение блока. Включённый блок с предметом, занятым другим
--- назначением платформы, не включается — панель предупреждает.
function apply.block_active(player, platform_index, id, index, active)
  local filter = registry_filter(platform_index, id)
  local blocks = filter and filters.copy_blocks(filter) or nil
  local block = blocks and blocks[index or 0] or nil
  if not block then
    return
  end
  local platform = platform_of(player, platform_index)
  if active == true and platform and apply.reject_foreign(player, platform, id, apply.block_items(platform, block)) then
    return
  end
  block.active = active == true
  apply.filter_patch(player, platform_index, id, { blocks = blocks })
end

--- Блоки всех назначений силы со ссылкой на группу `name`.
local function each_linked_block(force, name, visit)
  for _, other in pairs(force.platforms) do
    local entry = other.valid and other.hub and other.hub.valid and storage.v2 and storage.v2[other.index] or nil
    if entry then
      for _, filter in pairs(entry.filters) do
        for _, candidate in ipairs(filters.blocks_of(filter)) do
          if candidate.group == name then
            visit(other, filter, candidate)
          end
        end
      end
    end
  end
end

--- Переписать блок с группой: ссылка и предметы — в записи реестра.
local function link_block(player, platform_index, id, index, name, items)
  local filter = registry_filter(platform_index, id)
  local blocks = filter and filters.copy_blocks(filter) or nil
  if not (blocks and blocks[index or 0]) then
    return false
  end
  blocks[index].group = name
  blocks[index].items = items
  apply.filter_patch(player, platform_index, id, { blocks = blocks })
  return true
end

--- Предметы блока сейчас — отдельной копией (записи реестра и фильтры
--- ванильной группы не мутируются).
local function copy_items(items)
  local copy = {}
  for position, entry in ipairs(items or {}) do
    copy[position] = board_layout.copy_entry(entry, entry.pos)
  end
  return copy
end

--- Имя группы блока из окна «Изменить логистическую группу» — как у секции
--- хаба. Пустое имя: группа блока отпускается, её предметы остаются в
--- блоке. Имя существующей группы: блок подключается к ней и берёт её
--- фильтры. Незнакомое имя: новая группа с предметами блока; с `whole`
--- (Ctrl при подтверждении) группа блока переименовывается целиком — у
--- всех участников силы. false — на хабе не хватило секций.
function apply.group_set(player, platform_index, id, index, text, whole)
  local platform = platform_of(player, platform_index)
  local filter, block = block_of(platform_index, id, index)
  if not (platform and filter and block) then
    return false
  end
  local name = type(text) == 'string' and string.gsub(text, '^%s*(.-)%s*$', '%1') or ''
  if name == (block.group or '') then
    return true
  end
  local items = apply.block_items(platform, block)
  if name == '' then
    return link_block(player, platform_index, id, index, nil, copy_items(items))
  end
  if platform.hub.force.get_logistic_group(name) then
    -- One item — one assignment: a group that brings an item kept by
    -- another assignment of this platform is not linked; the pane warns.
    local linked = vanilla_groups.read(platform.hub.force, name) or {}
    if apply.reject_foreign(player, platform, id, linked) then
      return false
    end
    return link_block(player, platform_index, id, index, name, nil)
  end
  if block.group and whole then
    return apply.block_rename(player, platform_index, id, index, name)
  end
  if not vanilla_groups.write(platform.hub, name, items) then
    return false
  end
  return link_block(player, platform_index, id, index, name, nil)
end

--- «Удалить логистическую группу» из окна: группа уходит у всей силы, а
--- блоки всех назначений, ссылавшиеся на неё, остаются с её предметами как
--- безымянные — как осиротевшие секции хаба. false — группы нет.
function apply.group_delete(player, name)
  local force = player.force
  local group = type(name) == 'string' and force.get_logistic_group(name) or nil
  if not group then
    return false
  end
  local items = vanilla_groups.items(group.filters)
  vanilla_groups.busy = true
  force.delete_logistic_group(name)
  vanilla_groups.busy = false
  -- Осиротевшие блоки остаются с предметами группы как безымянные; предмет,
  -- занятый другим назначением, остаётся за назначением с меньшим номером.
  each_linked_block(force, name, function(other, filter, candidate)
    candidate.group = nil
    candidate.items = copy_items(items)
    filters.resync(other)
  end)
  refresh_model(player)
  return true
end

--- Группы силы, которые предлагает окно «Изменить логистическую группу»:
--- всё, кроме служебных групп самого мода (v2 и легаси).
function apply.player_groups(platform)
  local groups = {}
  for _, name in ipairs(vanilla_groups.names(platform.hub.force)) do
    if string.sub(name, 1, #SERVICE_MARK) ~= SERVICE_MARK then
      groups[#groups + 1] = name
    end
  end
  return groups
end

--- Окно «Изменить логистическую группу» блока: текущее имя, группы силы и
--- точка клика по карандашу — окно встаёт рядом с ней.
function apply.open_group(player, platform_index, id, index, cursor)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  if not (platform and block and apply.mount_group) then
    return
  end
  apply.mount_group(player.index, {
    player = player.index, platform = platform_index, filter = id, block = index,
    name = block.group or '',
    groups = apply.player_groups(platform),
    anchor = cursor and { x = cursor.x, y = cursor.y } or nil,
  })
end

--- Переименовать ванильную группу блока: участники силы переходят на новое
--- имя, ссылки реестра — тоже. false — имя занято, пусто или прежнее.
function apply.block_rename(player, platform_index, id, index, text)
  local platform = platform_of(player, platform_index)
  local _, block = block_of(platform_index, id, index)
  local name = type(text) == 'string' and string.gsub(text, '^%s*(.-)%s*$', '%1') or ''
  if not (platform and block and block.group) or name == '' or name == block.group then
    return false
  end
  local old = block.group
  if not vanilla_groups.rename(platform, old, name) then
    return false
  end
  local renamed = {}
  each_linked_block(platform.force, old, function(other, filter, candidate)
    candidate.group = name
    if not renamed[filter] then
      renamed[filter] = true
      filters.resync(other)
    end
  end)
  refresh_model(player)
  return true
end

--- Поставить фокус в элемент, который появится после этого клика.
function apply.focus(player_index, name)
  local queue = focus_queue[player_index] or {}
  queue[#queue + 1] = { name = name, tick = game.tick }
  focus_queue[player_index] = queue
end

--- Каждый тик: фокус в элементы, созданные после клика. Запрос ждёт
--- элемент FOCUS_TTL тиков, затем снимается.
function apply.on_tick()
  for player_index, queue in pairs(focus_queue) do
    local player = game.get_player(player_index)
    local rest = {}
    for _, request in ipairs(queue) do
      local element = nil
      if game.tick > request.tick and player then
        element = apply.find_element and apply.find_element(player, request.name) or nil
      end
      if element then
        pcall(function() element.focus() end)
      elseif game.tick - request.tick < FOCUS_TTL then
        rest[#rest + 1] = request
      end
    end
    focus_queue[player_index] = rest
  end
end

return apply
