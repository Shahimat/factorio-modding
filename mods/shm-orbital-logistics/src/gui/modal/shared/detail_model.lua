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

--- Фаза фильтра по текущему месту: цвет статуса и ключ подписи. В полёте
--- приём с платформ закрыт, транспорт держит груз, склад не работает.
local function status_of(filter, location)
  if location == nil then
    return 'off', { constants.PREFIX .. '.state-flight-' .. filter.kind }
  end
  if filter.kind == 'reserve' then
    return 'held', { constants.PREFIX .. '.state-reserve-' .. filter.source }
  end
  if filter.kind == 'transport' then
    local locked = filters.phase(filter, 'lock', location)
    if next(filter.to) == nil then
      return locked and 'held' or 'working',
        { constants.PREFIX .. (locked and '.state-transport-source' or '.state-transport-open') }
    end
    return locked and 'held' or 'working',
      { constants.PREFIX .. (locked and '.state-transport-held' or '.state-transport-dest') }
  end
  return 'working', { constants.PREFIX .. (filter.supply == 'planet' and '.state-depot-down' or '.state-depot-up') }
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
      local key = item.key(quota.name, nil)
      stored = stored + (snap.contents[key] or 0)
      incoming = incoming + (snap.incoming[key] or 0)
    end
    local status, caption = status_of(filter, snap.location)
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
        -- для тултипа, остаток в хабе и груз в пути — для слота.
        if entry.name and live[entry.name] == nil then
          local key = item.key(entry.name, nil)
          local prototype = prototypes.item[entry.name]
          live[entry.name] = {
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
      group = filters.group_name(platform.index, filter, 'lock'),
      kind = filter.kind,
      kind_index = V2_KIND_INDEX[filter.kind],
      from_names = sorted_names(filter.from),
      to_names = sorted_names(filter.to),
      from_set = filter.from,
      to_set = filter.to,
      source = filter.source,
      proxy = filter.proxy,
      supply = filter.supply,
      quota = filter.items,
      blocks = blocks,
      broken = filter.broken ~= nil,
      status_icon = '[img=' .. STATUS_ICONS[status] .. ']',
      status_caption = caption,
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
