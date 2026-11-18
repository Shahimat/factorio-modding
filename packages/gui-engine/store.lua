local CONSTANTS = require("gui-engine.shared.constants")
local VALUE = require("gui-engine.value")

local store = {}

local function checked_path(path)
  assert(type(path) == "table", "[gui-engine] path must be an array")
  local result = {}
  for key, part in pairs(path) do
    assert(type(key) == "number" and key >= 1 and key % 1 == 0 and key <= #path, "[gui-engine] dense path required")
    assert(type(part) == "string" or (type(part) == "number" and part == part and part ~= math.huge and part ~= -math.huge),
      "[gui-engine] invalid path segment")
    result[key] = part
  end
  for index = 1, #path do assert(path[index] ~= nil, "[gui-engine] dense path required") end
  return result
end

function store.ref(path)
  return {kind = CONSTANTS.REF_KIND, path = checked_path(path)}
end

function store.overlaps(first, second)
  for index = 1, math.min(#first, #second) do
    if first[index] ~= second[index] then return false end
  end
  return true
end

-- data остаётся исходной таблицей storage; подписчики живут только в локальном объекте.
function store.new(data, before_change)
  assert(type(data) == "table", "[gui-engine] model table required")
  local listeners = {}
  local next_id = 0
  local result = {}

  function result:ref(path) return store.ref(path) end

  function result:get(path)
    local current = data
    for _, part in ipairs(checked_path(path)) do
      if type(current) ~= "table" then return nil end
      current = current[part]
    end
    return VALUE.copy(current)
  end

  function result:notify(path)
    path = checked_path(path)
    if before_change then before_change() end
    for _, id in ipairs(VALUE.keys(listeners)) do
      local listener = listeners[id]
      if listener and store.overlaps(path, listener.path) then listener.callback(VALUE.copy(path)) end
    end
  end

  function result:set(path, item)
    path = checked_path(path)
    local copied = VALUE.copy(item)
    if VALUE.equal(self:get(path), copied) then return false end
    if before_change then before_change() end
    if #path == 0 then
      assert(type(copied) == "table", "[gui-engine] model root must remain a table")
      for key in pairs(data) do data[key] = nil end
      for key, child in pairs(copied) do data[key] = child end
    else
      local parent = data
      for index = 1, #path - 1 do
        local key = path[index]
        if parent[key] == nil then parent[key] = {} end
        assert(type(parent[key]) == "table", "[gui-engine] path crosses a scalar")
        parent = parent[key]
      end
      parent[path[#path]] = copied
    end
    self:notify(path)
    return true
  end

  function result:subscribe(path, callback)
    assert(type(callback) == "function", "[gui-engine] subscription callback required")
    next_id = next_id + 1
    local id = next_id
    listeners[id] = {path = checked_path(path), callback = callback}
    return function() listeners[id] = nil end
  end

  return result
end

return store
