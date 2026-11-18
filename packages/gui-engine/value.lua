local value = {}

function value.is_object(item)
  return type(item) == "userdata"
end

-- Снимок данных, а не ссылка на изменяемую таблицу. LuaObjects сохраняются как ссылки.
function value.copy(item, seen)
  local kind = type(item)
  assert(kind ~= "function" and kind ~= "thread", "[gui-engine] state/props must be serializable")
  if kind == "number" then
    assert(item == item and item ~= math.huge and item ~= -math.huge, "[gui-engine] finite number required")
  end
  if kind ~= "table" or value.is_object(item) then return item end
  seen = seen or {}
  if seen[item] then return seen[item] end
  local result = {}
  seen[item] = result
  for key, child in pairs(item) do
    assert(type(key) == "string" or type(key) == "number", "[gui-engine] string/number keys required")
    result[key] = value.copy(child, seen)
  end
  return result
end

function value.equal(a, b, seen)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" or value.is_object(a) or value.is_object(b) then return false end
  seen = seen or {}
  if seen[a] then return seen[a] == b end
  seen[a] = b
  for key, child in pairs(a) do
    if not value.equal(child, b[key], seen) then return false end
  end
  for key in pairs(b) do if a[key] == nil then return false end end
  return true
end

function value.keys(items)
  local keys = {}
  for key in pairs(items) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b)
    if type(a) == type(b) then return a < b end
    return type(a) < type(b)
  end)
  return keys
end

function value.readonly(items, seen)
  if type(items) ~= "table" or value.is_object(items) then return items end
  seen = seen or {}
  if seen[items] then return seen[items] end
  local proxy = {}
  seen[items] = proxy
  setmetatable(proxy, {
    __index = function(_, key) return value.readonly(items[key], seen) end,
    __newindex = function() error("[gui-engine] props are read-only", 2) end,
    __len = function() return #items end,
    __ipairs = function()
      local function next_item(_, index)
        index = index + 1
        if items[index] ~= nil then return index, value.readonly(items[index], seen) end
      end
      return next_item, proxy, 0
    end,
    __pairs = function()
      local function next_item(_, key)
        local next_key, child = next(items, key)
        if next_key ~= nil then return next_key, value.readonly(child, seen) end
      end
      return next_item, proxy, nil
    end,
    __metatable = false,
  })
  return proxy
end

function value.merge(defaults, overrides)
  local result = value.copy(defaults or {})
  for key, child in pairs(overrides or {}) do result[key] = value.copy(child) end
  return result
end

return value
