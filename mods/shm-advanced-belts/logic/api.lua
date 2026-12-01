local api = {}

local ALLOWED = {
  enabled = 'boolean',
  speed = 'number',
  color = 'table',
  recipes = 'table',
  technology = 'table',
  loader_technology = 'table',
}

local RECIPE_PARTS = { belt = true, underground = true, splitter = true, loader = true, loader_expensive = true }

local function fail(message)
  error('ShmAdvancedBelts: ' .. message, 3)
end

function api.new(keys)
  local known = {}
  for _, key in ipairs(keys) do
    known[key] = true
  end

  local overrides = {}
  local sealed = false
  local instance = {}

  function instance.configure(key, patch)
    if sealed then
      fail('тиры уже собраны — вызывайте API в data.lua своего мода')
    end
    if not known[key] then
      fail('неизвестный тир «' .. tostring(key) .. '»')
    end
    if type(patch) ~= 'table' then
      fail('ожидается таблица полей тира')
    end
    for field, value in pairs(patch) do
      local expected = ALLOWED[field]
      if expected == nil then
        fail('неизвестное поле «' .. tostring(field) .. '» у тира ' .. key)
      end
      if type(value) ~= expected then
        fail('поле «' .. field .. '» у тира ' .. key .. ' должно быть ' .. expected)
      end
    end
    for part in pairs(patch.recipes or {}) do
      if not RECIPE_PARTS[part] then
        fail('неизвестный рецепт «' .. tostring(part) .. '» у тира ' .. key)
      end
    end
    local target = overrides[key] or {}
    overrides[key] = target
    for field, value in pairs(patch) do
      if type(value) == 'table' and type(target[field]) == 'table' and field ~= 'color' then
        for k, v in pairs(value) do
          target[field][k] = v
        end
      else
        target[field] = value
      end
    end
  end

  function instance.set_enabled(key, enabled)
    instance.configure(key, { enabled = enabled })
  end

  function instance._take()
    sealed = true
    return overrides
  end

  return instance
end

return api
