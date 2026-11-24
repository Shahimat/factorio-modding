-- Domain application path of the detail area: the v2 filters of one
-- platform. Game-coupled on purpose: the feat layer owns domain actions;
-- components call these from their action handlers, never from render.
--
-- Every edit is applied and shown in the tick of the click: the edit goes
-- to the registry (the source of truth) and the gui model is rebuilt right
-- away, through the hook the model module installs at load. require inside
-- an event handler is forbidden in simulations, hence the hooks.

local controller = require('prototypes.controller')
local filters = require('prototypes.filters')

local FOCUS_TTL = 10

local apply = {}

--- Проводится модулем модели при загрузке: пересобрать снимок силы сейчас.
apply.refresh_force = nil

--- Проводится модулем движка при загрузке: элемент по имени в окне игрока —
--- чтобы поставить фокус в поле, появившееся после клика.
apply.find_element = nil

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

--- Создаёт пустой фильтр v2 с именем по умолчанию: данные карты, поэтому имя
--- нейтральное английское, как у служебной группы мода. Первый фильтр
--- передаёт хаб схеме v2 — перехват снимает легаси-состояние платформы.
function apply.filter_add(player, platform_index)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  local entry = storage.v2 and storage.v2[platform.index]
  local n = entry and entry.next_id or 1
  write_filter(platform, { name = 'Filter ' .. n, kind = 'reserve', source = 'planet', items = {} })
  refresh_model(player)
end

--- Правка фильтра: патч накладывается на запись реестра, а не на снимок
--- панели — два действия в одном тике не затирают друг друга. Поля с false
--- требуют явной проверки на nil.
function apply.filter_patch(player, platform_index, id, patch)
  local platform = platform_of(player, platform_index)
  local entry = platform and storage.v2 and storage.v2[platform.index]
  local filter = entry and entry.filters[id]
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
    proxy = patch.proxy ~= nil and patch.proxy or filter.proxy,
    supply = patch.supply ~= nil and patch.supply or filter.supply,
    items = patch.items ~= nil and patch.items or filter.items,
  })
  refresh_model(player)
end

--- Удаляет фильтр: секции, пустые группы и запись реестра.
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

--- Предметы доски из её события: строки без имени пропускаются.
function apply.board_items(event)
  local items = {}
  for _, entry in ipairs(event.payload.items) do
    if entry.name then
      items[#items + 1] = { name = entry.name, min = entry.min }
    end
  end
  return items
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
