local CONSTANTS = require("gui-engine.shared.constants")
local VALUE = require("gui-engine.value")

local binding = {}

function binding.bind(source, map)
  assert(type(source) == "string" or (type(source) == "table" and source.kind == CONSTANTS.REF_KIND),
    "[gui-engine] bind expects a state name or store.ref")
  assert(map == nil or type(map) == "function", "[gui-engine] binding mapper must be a function")
  return {kind = CONSTANTS.BIND_KIND, source = source, map = map}
end

function binding.prop(name, map)
  assert(type(name) == "string", "[gui-engine] prop name required")
  return {kind = CONSTANTS.BIND_KIND, source = name, scope = "props", map = map}
end

local function dependency(paths, path, current)
  for _, old in ipairs(paths) do if VALUE.equal(old, path) then return end end
  paths[#paths + 1] = VALUE.copy(path)
  paths.snapshots = paths.snapshots or {}
  paths.snapshots[#paths] = {value = VALUE.copy(current)}
end

function binding.resolve(item, context, model, paths)
  if type(item) ~= "table" or VALUE.is_object(item) then return item end
  if item.kind == CONSTANTS.REF_KIND then
    local current = model:get(item.path)
    dependency(paths, item.path, current)
    return current
  end
  if item.kind == CONSTANTS.BIND_KIND then
    local current
    if type(item.source) == "table" then
      current = binding.resolve(item.source, context, model, paths)
    elseif item.scope == "props" then
      current = context.props[item.source]
    else
      current = context:get(item.source)
    end
    if item.map then return item.map(current) end
    return current
  end
  local result = {}
  for key, child in pairs(item) do result[key] = binding.resolve(child, context, model, paths) end
  return result
end

-- Пропсы экземпляра сериализуемы. Мапперы остаются в view/render, не в storage.
function binding.props(items)
  assert(items == nil or type(items) == "table", "[gui-engine] props table required")
  local function check(item, seen)
    if type(item) ~= "table" or VALUE.is_object(item) then return end
    assert(item.kind ~= CONSTANTS.BIND_KIND, "[gui-engine] pass a value or store.ref as component props")
    seen = seen or {}
    if seen[item] then return end
    seen[item] = true
    for _, child in pairs(item) do check(child, seen) end
  end
  check(items)
  return VALUE.copy(items or {})
end

function binding.sources(paths, model)
  local result = {}
  for index, path in ipairs(paths) do result[index] = {value = model:get(path)} end
  return result
end

return binding
