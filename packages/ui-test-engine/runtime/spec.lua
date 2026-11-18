local CONSTANTS = require("shared.constants")

local spec = {}

local function timeout(settings, fallback)
  local milliseconds = (settings or {}).timeout
  if milliseconds == nil then return fallback end
  assert(type(milliseconds) == "number" and milliseconds >= 0, "[e2e] timeout must be nonnegative milliseconds")
  return math.ceil(milliseconds * CONSTANTS.TICKS_PER_SECOND / 1000)
end

local function equal(actual, expected, seen)
  if actual == expected then return true end
  if type(actual) ~= "table" or type(expected) ~= "table" then return false end
  seen = seen or {}
  if seen[actual] then return seen[actual] == expected end
  seen[actual] = expected
  for key, value in pairs(actual) do if not equal(value, expected[key], seen) then return false end end
  for key in pairs(expected) do if actual[key] == nil then return false end end
  return true
end

local function contains(actual, expected)
  if type(actual) ~= "table" or type(expected) ~= "table" then return equal(actual, expected) end
  for key, value in pairs(expected) do if not contains(actual[key], value) then return false end end
  return true
end

local function inspect(value, seen)
  if type(value) == "string" then return string.format("%q", value) end
  if type(value) ~= "table" then return tostring(value) end
  seen = seen or {}
  if seen[value] then return "<cycle>" end
  seen[value] = true
  local keys, parts = {}, {}
  for key in pairs(value) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, key in ipairs(keys) do parts[#parts + 1] = tostring(key) .. "=" .. inspect(value[key], seen) end
  seen[value] = nil
  return "{" .. table.concat(parts, ", ") .. "}"
end

local function copy(items)
  local result = {}
  for index, item in ipairs(items) do result[index] = item end
  return result
end

function spec.new(options)
  options = options or {}
  local suite = {name = options.name or "spec", tests = {}}
  local scopes = {{name = "", before = {}, after = {}}}
  local names = {}
  local active

  local function add_step(step)
    assert(active and active.collecting, "[e2e] page actions must be declared in a test or hook")
    if active.terminal then
      active.terminal_error = active.terminal_error or "[e2e] screenshot must be the last queued operation; commands or hooks cannot follow it"
    end
    if step.kind == "capture" then active.terminal = true end
    active.queue[#active.queue + 1] = step
  end

  local function locator(description)
    local result = {_locator = description}
    function result:click(settings)
      add_step({kind = "click", locator = description, timeout = timeout(settings, CONSTANTS.ACTION_TIMEOUT)})
    end
    function result:getByRole(role, settings)
      return locator({kind = "role", role = role, name = (settings or {}).name, parent = description})
    end
    function result:getByText(text)
      return locator({kind = "text", text = text, parent = description})
    end
    function result:nth(index)
      assert(type(index) == "number" and index >= 0 and index % 1 == 0, "[e2e] nth expects a zero-based index")
      return locator({kind = "nth", index = index, parent = description})
    end
    function result:first() return self:nth(0) end
    return result
  end

  local function page_for(backend)
    local page = {playerIndex = backend.playerIndex}
    function page:getByRole(role, settings)
      return locator({kind = "role", role = role, name = (settings or {}).name})
    end
    function page:getByText(text) return locator({kind = "text", text = text}) end
    function page:getByTestId(name) return locator({kind = "id", name = name}) end
    function page:evaluate(callback, argument)
      assert(type(callback) == "function", "[e2e] evaluate expects a function")
      local value = {_evaluation = true}
      add_step({kind = "evaluate", callback = function() value.current = callback(argument); value.ready = true end})
      return value
    end
    function page:waitForFunction(callback, settings)
      add_step({kind = "wait", callback = callback, timeout = timeout(settings, CONSTANTS.EXPECT_TIMEOUT)})
    end
    function page:waitForTimeout(milliseconds)
      assert(type(milliseconds) == "number" and milliseconds >= 0, "[e2e] nonnegative wait duration required")
      local until_tick
      add_step({kind = "wait", timeout = math.ceil(milliseconds * CONSTANTS.TICKS_PER_SECOND / 1000) + 1,
        callback = function()
          until_tick = until_tick or backend.tick() + math.ceil(milliseconds * CONSTANTS.TICKS_PER_SECOND / 1000)
          return backend.tick() >= until_tick
        end})
    end
    function page:screenshot(settings)
      local name = (settings or {}).name
      assert(name == "before" or name == "after", "[e2e] screenshot name must be before or after")
      add_step({kind = "capture", role = name, timeout = 0})
    end
    return page
  end

  local function assertion(actual, message, polling, poll_timeout)
    local negated = false
    local result = {}
    local function match(matcher, expected, predicate, property)
      local step = {
        kind = "expect", actual = actual, expected = expected, predicate = predicate, property = property,
        name = message or ((negated and "not " or "") .. matcher), negated = negated,
        timeout = polling and (poll_timeout or CONSTANTS.EXPECT_TIMEOUT) or 0,
      }
      if type(actual) == "table" and actual._locator then step.timeout = CONSTANTS.EXPECT_TIMEOUT end
      assert(active, "[e2e] expect must run inside a test or evaluate callback")
      if active.collecting then add_step(step) else active:assert_now(step) end
    end
    function result:toBe(expected) match("toBe", expected, function(a, b) return a == b end) end
    function result:toEqual(expected) match("toEqual", expected, equal) end
    function result:toMatchObject(expected) match("toMatchObject", expected, contains) end
    function result:toBeTruthy() match("toBeTruthy", true, function(a) return not not a end) end
    function result:toBeFalsy() match("toBeFalsy", false, function(a) return not a end) end
    function result:toBeGreaterThan(expected) match("toBeGreaterThan", expected, function(a, b) return a > b end) end
    function result:toBeLessThan(expected) match("toBeLessThan", expected, function(a, b) return a < b end) end
    function result:toContain(expected)
      match("toContain", expected, function(a, b)
        if type(a) == "string" then return a:find(b, 1, true) ~= nil end
        for _, item in ipairs(a) do if equal(item, b) then return true end end
        return false
      end)
    end
    function result:toThrow(fragment)
      match("toThrow", fragment or "", function(callback, expected)
        local ok, err = pcall(callback)
        return not ok and tostring(err):find(expected, 1, true) ~= nil
      end)
    end
    function result:toBeVisible() match("toBeVisible", true, equal, "visible") end
    function result:toBeHidden() match("toBeHidden", false, equal, "visible") end
    function result:toBeEnabled() match("toBeEnabled", true, equal, "enabled") end
    function result:toBeDisabled() match("toBeDisabled", false, equal, "enabled") end
    function result:toHaveText(expected) match("toHaveText", expected, equal, "text") end
    function result:toHaveValue(expected) match("toHaveValue", expected, equal, "value") end
    function result:toHaveCount(expected) match("toHaveCount", expected, equal, "count") end
    setmetatable(result, {__index = function(_, key)
      if key == "not" or key == "not_" then negated = not negated; return result end
    end})
    return result
  end

  suite.expect = setmetatable({
    poll = function(callback, settings)
      local message = type(settings) == "string" and settings or (settings or {}).message
      local duration = timeout(type(settings) == "table" and settings or nil, CONSTANTS.EXPECT_TIMEOUT)
      return assertion(callback, message, true, duration)
    end,
  }, {__call = function(_, actual, message) return assertion(actual, message, false) end})

  function suite.describe(name, callback)
    assert(not active and type(name) == "string" and name ~= "", "[e2e] named describe required during collection")
    scopes[#scopes + 1] = {name = name, before = {}, after = {}}
    callback()
    scopes[#scopes] = nil
  end
  function suite.beforeEach(callback)
    local scope = scopes[#scopes]
    scope.before[#scope.before + 1] = callback
  end
  function suite.afterEach(callback)
    local scope = scopes[#scopes]
    scope.after[#scope.after + 1] = callback
  end
  suite.test = setmetatable({
    describe = suite.describe, beforeEach = suite.beforeEach, afterEach = suite.afterEach,
  }, {__call = function(_, name, callback)
    assert(not active and type(callback) == "function", "[e2e] test callback required during collection")
    local parts, before, after = {}, {}, {}
    for _, scope in ipairs(scopes) do
      if scope.name ~= "" then parts[#parts + 1] = scope.name end
      for _, hook in ipairs(scope.before) do before[#before + 1] = hook end
    end
    for index = #scopes, 1, -1 do
      for _, hook in ipairs(scopes[index].after) do after[#after + 1] = hook end
    end
    parts[#parts + 1] = name
    local title = table.concat(parts, " › ")
    assert(not names[title], "[e2e] duplicate test: " .. title)
    names[title] = true
    suite.tests[#suite.tests + 1] = {name = title, callback = callback, before = before, after = after}
  end})
  suite.it = suite.test

  function suite:runner(backend)
    assert(#self.tests > 0, "[e2e] empty suite")
    local runner = {index = 0, done = false, results = {}, backend = backend}
    local page = page_for(backend)
    local function resolve(value)
      if type(value) == "table" and value._evaluation then
        assert(value.ready, "[e2e] evaluate result is not ready")
        return value.current
      end
      return value
    end
    local function measure(step)
      local actual = resolve(step.actual)
      if step.property then actual = backend.read(actual._locator, step.property)
      elseif step.timeout > 0 and type(actual) == "function" then actual = actual() end
      local expected = resolve(step.expected)
      local passed = step.predicate(actual, expected)
      if step.negated then passed = not passed end
      return {name = step.name, passed = passed,
        detail = "expected " .. (step.negated and "not " or "") .. inspect(expected) .. ", actual " .. inspect(actual)}
    end
    function runner:assert_now(step)
      local check = measure(step)
      self.checks[#self.checks + 1] = check
      assert(check.passed, "[e2e] " .. check.name .. ": " .. check.detail)
    end
    local function collect(callback)
      active = runner
      runner.collecting = true
      local ok, err = pcall(callback, page)
      runner.collecting = false
      active = nil
      return ok, err
    end
    local function fail(err)
      runner.error = runner.error or tostring(err)
      runner.checks[#runner.checks + 1] = {name = "execution", passed = false, detail = tostring(err)}
      if backend.cancel and not runner.terminal_executed then backend.cancel() end
      if runner.in_teardown then
        runner.position = runner.position + 1
      else
        runner.queue = copy(runner.teardown)
        runner.teardown = {}
        runner.position = 1
        runner.in_teardown = true
      end
      runner.started = nil
    end
    local function start()
      runner.index = runner.index + 1
      local definition = suite.tests[runner.index]
      if not definition then runner.done = true; return end
      runner.current, runner.checks, runner.error = definition, {}, nil
      runner.in_teardown = false
      runner.terminal, runner.terminal_error, runner.terminal_executed = false, nil, false
      runner.queue, runner.teardown, runner.position, runner.started = {}, {}, 1, nil
      runner.test_started = backend.tick()
      backend.emit{type = "test-start", id = tostring(runner.index), name = definition.name}
      local function invoke(callback, current_page)
        if runner.terminal then
          runner.terminal_error = runner.terminal_error or "[e2e] screenshot must be the last queued operation; commands or hooks cannot follow it"
        end
        callback(current_page)
      end
      local ok, err = collect(function(current_page)
        for _, hook in ipairs(definition.before) do invoke(hook, current_page) end
        invoke(definition.callback, current_page)
      end)
      local body = runner.queue
      runner.queue = {}
      local teardown_ok, teardown_err = collect(function(current_page)
        for _, hook in ipairs(definition.after) do invoke(hook, current_page) end
      end)
      runner.teardown, runner.queue = runner.queue, body
      if runner.terminal and runner.index < #suite.tests then
        runner.terminal_error = runner.terminal_error or "[e2e] terminal screenshot is only allowed in the final test of a process"
      end
      if runner.terminal_error then
        -- Неверный terminal-план не запрашивает снимок. Обычный cleanup остаётся:
        -- ошибку нельзя скрыть пропуском afterEach или разрушить GUI после request.
        local cleanup = {}
        for _, step in ipairs(runner.teardown) do
          if step.kind ~= "capture" then cleanup[#cleanup + 1] = step end
        end
        runner.teardown = cleanup
        fail(runner.terminal_error)
      elseif not teardown_ok then fail(teardown_err) elseif not ok then fail(err) end
    end
    local function finish()
      if #runner.checks == 0 and not runner.error then
        runner.error = "[e2e] test has no assertions"
        runner.checks[1] = {name = "assertions", passed = false, detail = runner.error}
      end
      local result = {
        type = "test-end", id = tostring(runner.index), name = runner.current.name, checks = runner.checks,
        passed = runner.error == nil, error = runner.error,
        duration = backend.tick() - runner.test_started,
      }
      runner.results[#runner.results + 1] = result
      backend.emit(result)
      runner.current = nil
    end
    function runner:update()
      if self.done then return end
      if not self.current then start() end
      if self.done then return end
      for _ = 1, CONSTANTS.MAX_STEPS_PER_UPDATE do
        local step = self.queue[self.position]
        if not step then
          if #self.teardown > 0 then
            self.queue, self.teardown, self.position = self.teardown, {}, 1
            self.in_teardown = true
          else finish(); return end
        else
          self.started = self.started or backend.tick()
          active = self
          local ok, ready = pcall(function()
            if step.kind == "evaluate" then step.callback(); return true end
            if step.kind == "expect" then
              local success, check = pcall(measure, step)
              if success and check.passed then self.checks[#self.checks + 1] = check; return true end
              if backend.tick() - self.started >= step.timeout then
                if success then self.checks[#self.checks + 1] = check end
                error(success and ("[e2e] " .. check.name .. ": " .. check.detail) or tostring(check), 0)
              end
              return false
            end
            if step.kind == "wait" then return step.callback() == true end
            if step.kind == "click" then return backend.click(step.locator, tostring(self.index) .. ":" .. self.position) end
            if step.kind == "capture" then
              local ready = backend.capture(step.role)
              if ready then self.terminal_executed = true end
              return ready
            end
            error("[e2e] unknown step")
          end)
          active = nil
          if not ok then fail(ready)
          elseif ready then self.position = self.position + 1; self.started = nil
          elseif backend.tick() - self.started >= step.timeout then
            fail("[e2e] " .. step.kind .. " timed out after " .. step.timeout .. " ticks")
          else return end
        end
      end
      if self.current then fail("[e2e] too many synchronous steps") end
    end
    return runner
  end
  return suite
end

return spec
