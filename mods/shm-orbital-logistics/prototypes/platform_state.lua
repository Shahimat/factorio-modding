-- Реестр платформ: след мода на каждой платформе, канон владения
-- выключениями секций груза и обратного включения на отлёте — здесь.
-- storage.platforms[index] = {
--   own = индекс служебной секции, written = её фильтры, как мод их записал,
--   service = true — служебная секция уже в своей группе (для миграции),
--   released = { [группа] = true } — секции груза, выключенные модом,
--   owned_off = { [группа] = { флаги } } — чьё каждое выключение в группе:
--   true — выключил мод, false — секция была выключена игроком до мода или
--   игрок вернул галочку; флаги по позициям среди секций группы на хабе,
-- }

local own_section = require('prototypes.own_section')
local cache = require('prototypes.cache')

local platform_state = {}

local function prune(map, alive)
  for key in pairs(map) do
    if not alive[key] then
      map[key] = nil
    end
  end
end

function platform_state.of(platform)
  storage.platforms = storage.platforms or {}
  local state = storage.platforms[platform.index]
  if not state then
    state = { released = {}, service = true }
    storage.platforms[platform.index] = state
  end
  return state
end

--- Был ли у мода след на платформе с этим индексом.
function platform_state.exists(index)
  return storage.platforms and storage.platforms[index] ~= nil
end

--- След мода не нужен хабу, где мод ничего не держит: иначе платформа
--- читалась бы целиком на каждом проходе.
function platform_state.clear(index)
  if storage.platforms then
    storage.platforms[index] = nil
  end
end

function platform_state.prune(alive)
  prune(storage.platforms or {}, alive)
end

function platform_state.reset()
  storage.platforms = {}
end

--- Выключенные модом секции груза помнятся по имени группы, а не по номеру:
--- игрок может удалить или переставить секцию выше, и номер уедет. По номеру
--- мод тогда не находил свою выключенную секцию и не включал её обратно.
--- ЧЬЁ выключение — по позиции среди секций группы на хабе: удаление секции
--- выше состав группы не меняет, позиция переживает такие правки; добавление
--- или удаление члена группы счёт ломает — владение сбрасывается, и мод на
--- отлёте ведёт себя по-старому (включает все выключенные секции группы).
--- Пока группа держится выключенной, включённая игроком секция перестаёт
--- быть выключением мода: даже если игрок до отлёта снимет её галочку
--- обратно, после отлёта мод её не тронет.
function platform_state.write_release(hub, state, release)
  local sections = hub.get_logistic_sections()
  local released = state.released
  local owned_off = state.owned_off or {}
  state.owned_off = owned_off
  for group in pairs(released) do
    local flags = owned_off[group]
    if flags then
      local members = 0
      for index = 1, sections.sections_count do
        local section = sections.get_section(index)
        if section.is_manual and section.group == group then
          members = members + 1
          if section.active and flags[members] ~= nil then
            flags[members] = false
          end
        end
      end
      if members ~= #flags then
        owned_off[group] = nil
      end
    end
  end
  local wanted = {}
  for index in pairs(release) do
    local section = sections.get_section(index)
    if section and section.group ~= '' then
      wanted[section.group] = true
    end
  end
  for group in pairs(released) do
    if not wanted[group] then
      local flags = owned_off[group]
      local members = 0
      for index = 1, sections.sections_count do
        local section = sections.get_section(index)
        if section.is_manual and section.group == group then
          members = members + 1
          -- Галочка игрока (false в flags) не трогается: мод включает
          -- только то, что выключил сам.
          if not section.active and not (flags and flags[members] == false) then
            section.active = true
          end
        end
      end
      released[group] = nil
      owned_off[group] = nil
    end
  end
  for group in pairs(wanted) do
    if not released[group] then
      released[group] = true
      local flags = {}
      local members = 0
      for index = 1, sections.sections_count do
        local section = sections.get_section(index)
        if section.is_manual and section.group == group then
          members = members + 1
          -- Секция, уже выключенная до нас, — выключение игрока: после отлёта
          -- её галочка вернётся игроку такой же, как была.
          flags[members] = section.active
          section.active = false
        end
      end
      owned_off[group] = flags
    end
  end
end

--- Миграции сохранений прежних версий для реестра:
--- - выключенные секции помнились по номеру (`released[номер] = группа`) —
---   переводятся на имя группы;
--- - служебная секция была без группы и узнавалась по содержимому — такая
---   снимается, на следующем проходе мод заведёт её в служебной группе.
function platform_state.migrate(by_index)
  for index, state in pairs(storage.platforms or {}) do
    local platform = by_index[index]
    if state.own and state.written and not state.service and platform and platform.valid and platform.hub and platform.hub.valid then
      local sections = platform.hub.get_logistic_sections()
      local section = sections.get_section(state.own)
      if section and section.is_manual and section.group == '' and own_section.same(cache.read(section), state.written) then
        sections.remove_section(state.own)
      end
      state.own = nil
      state.written = nil
    end
    state.service = true
  end
  for _, state in pairs(storage.platforms or {}) do
    local converted = {}
    for key, value in pairs(state.released or {}) do
      if type(key) == 'number' then
        converted[value] = true
      else
        converted[key] = value
      end
    end
    state.released = converted
  end
end

return platform_state
