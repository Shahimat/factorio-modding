-- Domain computation for the platform detail area: the v2 filter registry
-- plus the hub snapshot as plain display data for the components. Game data
-- reads (storage) happen here, never in render. Only the mod's own registry
-- is shown: the player's groups — with or without legacy tags — stay on the
-- hub as ordinary sections (owner's decision 2026-11-24).

local item = require('prototypes.item')
local filters = require('prototypes.filters')
local vanilla_groups = require('prototypes.vanilla_groups')
local items_available = require('prototypes.items_available')
local constants = require('src.gui.modal.shared.constants')

local detail_model = {}

local V2_KIND_INDEX = { reserve = 1, transport = 2, depot = 3 }

local STATUS_ICONS = {
  working = 'utility/status_working',
  held = 'utility/status_yellow',
  off = 'utility/status_blue',
}

--- Строка состояния по текущему месту — предикатам назначения (чистая
--- часть prototypes/filters): цвет статуса и ключ подписи. В полёте приём
--- закрыт и груз держится. Запас над планетой вне «Откуда» только держит
--- груз; транспорт на планете из обоих списков и принимает, и отдаёт; склад
--- вне рабочих орбит хранит груз, с прокси — сначала снабжает заборщиков.
local function status_of(filter, location)
  local prefix = constants.PREFIX
  if location == nil then
    return 'off', { prefix .. '.state-flight-' .. filter.kind }
  end
  if filter.kind == 'reserve' then
    if filters.takes_from_planet(filter, location) or filters.takes_pods(filter, location) then
      return 'held', { prefix .. '.state-reserve-' .. filter.source }
    end
    return 'held', { prefix .. '.state-reserve-held' }
  end
  if filter.kind == 'transport' then
    local intake = filters.takes_from_planet(filter, location)
    local give = filters.gives_to_pad(filter, location)
    -- «Отдаём: Платформам» — площадке здесь не отдаётся, груз уходит
    -- капсулами мода: строка состояния называет получателя.
    local give_pods = filters.transport_gives(filter, location)
    if intake and (give or give_pods) then
      return 'working', { prefix .. (give and '.state-transport-both' or '.state-transport-both-platforms') }
    end
    if give or give_pods then
      local open = next(filter.to) == nil
      local key
      if give then
        key = open and '.state-transport-open' or '.state-transport-dest'
      else
        key = open and '.state-transport-open-platforms' or '.state-transport-dest-platforms'
      end
      return 'working', { prefix .. key }
    end
    if intake then
      return 'held', { prefix .. '.state-transport-source' }
    end
    return 'held', { prefix .. '.state-transport-held' }
  end
  if not filters.working(filter, location) then
    return 'held', { prefix .. '.state-depot-held' }
  end
  if filter.supply == 'planet' then
    return 'working', { prefix .. (filter.proxy and '.state-depot-down-proxy' or '.state-depot-down') }
  end
  return 'working', { prefix .. (filter.proxy and '.state-depot-up-proxy' or '.state-depot-up') }
end

local function sorted_names(set)
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

--- Rows of the v2 filter list, straight from the registry: the named
--- filters with their places, source, supply, item quotas, one status line
--- by the current orbit, and the live item counts from the hub snapshot.
function detail_model.build_v2(platform, snap)
  local entry = storage.v2 and storage.v2[platform.index]
  local rows = {}
  if not entry then
    return rows
  end
  local ids = {}
  for id in pairs(entry.filters) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local filter = entry.filters[id]
    local stored, incoming = 0, 0
    for _, quota in ipairs(filter.items) do
      -- Остаток и груз в пути считаются по паре «имя + качество» записи —
      -- той же, по которой назначение пишет секции хаба.
      local key = item.key_of(quota)
      stored = stored + (snap.contents[key] or 0)
      incoming = incoming + (snap.incoming[key] or 0)
    end
    local status, caption = status_of(filter, snap.location)
    -- Приём разрешён на этом месте (хотя бы один путь): только тогда
    -- нехватающий слот доски краснеет (shared/slot_state).
    local intake_open = filters.takes_from_planet(filter, snap.location) or filters.takes_pods(filter, snap.location)
    -- Один предмет — одно назначение (пара «имя + качество»): предметы,
    -- оставшиеся за другим назначением платформы, и отказанное добавление —
    -- красные строки панели с именем предмета и того назначения.
    local notices = {}
    for key, holder in pairs(filter.duplicates or {}) do
      local name, quality = item.split(key)
      notices[#notices + 1] = { kind = 'duplicate', item = name, quality = quality, key = key, other = holder }
    end
    local force_notices = storage.v2_notices and storage.v2_notices[platform.force.name]
    local notice = force_notices and force_notices[platform.index] and force_notices[platform.index][id]
    if notice and (filters.item_owner(platform, notice.item) or id) ~= id then
      local name, quality = item.split(notice.item)
      notices[#notices + 1] = { kind = 'rejected', item = name, quality = quality, key = notice.item, other = notice.other }
    end
    table.sort(notices, function(a, b)
      return a.kind == b.kind and a.key < b.key or a.kind < b.kind
    end)
    for _, line in ipairs(notices) do
      local holder = entry.filters[line.other]
      line.other_caption = holder and (holder.name ~= '' and holder.name or { constants.PREFIX .. '.filter-unnamed', line.other })
        or tostring(line.other)
    end
    -- Blocks of the filter: an inline item list or a vanilla logistic group
    -- of the force (read live; a missing group shows as empty and broken).
    local blocks = {}
    for index, block in ipairs(filters.blocks_of(filter)) do
      local items = block.items or {}
      if block.group then
        items = vanilla_groups.read(platform.hub.force, block.group)
      end
      local live = {}
      for _, entry in ipairs(items or {}) do
        -- Живые данные предмета читаются один раз на блок: имя и описание
        -- для тултипа, остаток в хабе и груз в пути — для слота; всё по
        -- паре «имя + качество» записи.
        local key = item.key_of(entry)
        if entry.name and live[key] == nil then
          local prototype = prototypes.item[entry.name]
          live[key] = {
            label = prototype and prototype.localised_name or entry.name,
            stored = snap.contents[key] or 0,
            incoming = snap.incoming[key] or 0,
          }
        end
      end
      blocks[index] = {
        index = index,
        group = block.group,
        active = block.active ~= false,
        items = items or {},
        missing = block.group ~= nil and items == nil,
        live = live,
      }
    end
    rows[#rows + 1] = {
      index = id,
      v2 = true,
      platform = platform.index,
      name = filter.name,
      -- Без имени фильтр показывается локализованным «Фильтр N».
      caption = filter.name ~= '' and filter.name or { constants.PREFIX .. '.filter-unnamed', id },
      group = filters.group_name(platform.index, filter, filters.HOLD),
      kind = filter.kind,
      kind_index = V2_KIND_INDEX[filter.kind],
      from_names = sorted_names(filter.from),
      to_names = sorted_names(filter.to),
      from_set = filter.from,
      to_set = filter.to,
      source = filter.source,
      sink = filters.sink_of(filter),
      proxy = filter.proxy,
      supply = filter.supply,
      quota = filter.items,
      blocks = blocks,
      broken = filter.broken ~= nil,
      notices = notices,
      status_icon = '[img=' .. STATUS_ICONS[status] .. ']',
      status_caption = caption,
      intake_open = intake_open == true,
      incoming = incoming,
      stored = stored,
      -- The items an empty slot may take: one shared list per force, its
      -- version changes when the list is rebuilt after a research.
      available = items_available.of(platform.hub.force),
      available_version = items_available.version(platform.hub.force),
    }
  end
  return rows
end

--- Everything the detail area renders, computed from one snapshot. The
--- groups of the force are read by shared/apply when the change-group
--- window opens, not per snapshot.
function detail_model.build(platform, snap)
  return {
    location = snap.location,
    warnings = {},
    v2_filters = detail_model.build_v2(platform, snap),
  }
end

return detail_model
