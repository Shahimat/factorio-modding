local debug_setting = settings.startup['shm-orbital-logistics-debug']
local test_engine = script.active_mods['shm-ui-test-engine'] ~= nil
local diagnostics = test_engine or (debug_setting and debug_setting.value)

local guard = { test_adapter = test_engine and debug_setting ~= nil }

local function propagate(ok, ...)
  if not ok then
    error((...), 0)
  end
  return ...
end

function guard.wrap(name, handle, category)
  if not diagnostics then
    return handle
  end
  local prefix = (category or 'OL-GUI-ERROR') .. ' ' .. name .. ': '
  local function report(cause)
    local trace = debug.traceback(tostring(cause), 2)
    log(prefix .. trace)
    return trace
  end
  return function(...)
    return propagate(xpcall(handle, report, ...))
  end
end

return guard
