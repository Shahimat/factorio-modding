local SPEC = require("spec")
local PAGE = require("spec-page")

local function backend()
  local clock = 0
  local result = {playerIndex = 1, events = {}, captures = {}, value = "0", calls = 0}
  function result.tick() return clock end
  function result.emit(event) result.events[#result.events + 1] = event end
  function result.read(_, property) return property == "visible" or result.value end
  function result.click()
    result.calls = result.calls + 1
    result.value = "1"
    return true
  end
  function result.capture(role)
    result.captures[#result.captures + 1] = role
    result.emit{type = "capture-request", role = role}
    return true
  end
  function result.advance() clock = clock + 1 end
  return result
end

local function run(suite, engine)
  engine = engine or backend()
  local runner = suite:runner(engine)
  for _ = 1, 1000 do
    engine.advance()
    runner:update()
    if runner.done then return runner end
  end
  error("runner did not finish")
end

describe("native E2E spec API", function()
  it("collects describe/test/it and executes the body once without replay", function()
    local suite, calls = SPEC.new(), 0
    local test, expect = suite.test, suite.expect
    suite.describe("Counter", function()
      test("clicks", function(page)
        calls = calls + 1
        page:getByRole("button", {name = "+"}):click()
        expect(page:getByText("1")):toHaveText("1")
      end)
      suite.it("alias", function() expect(2):toBe(2) end)
    end)
    assert_eq(calls, 0)
    local engine = backend()
    local runner = run(suite, engine)
    assert_eq(calls, 1)
    assert_eq(engine.calls, 1)
    assert_eq(runner.results[1].name, "Counter › clicks")
    assert_true(runner.results[1].passed)
    assert_true(runner.results[2].passed)
  end)

  it("evaluates values after preceding actions and supports ordinary assertions inside evaluate", function()
    local suite, engine = SPEC.new(), backend()
    local expect = suite.expect
    suite.test("deferred", function(page)
      page:getByRole("button"):click()
      local value = page:evaluate(function()
        expect(engine.value, "actual state after click"):toBe("1")
        return {count = 1}
      end)
      expect(value):toEqual({count = 1})
      expect({nested = {count = 1}, extra = 2}):toMatchObject({nested = {count = 1}})
      expect("ready").not_:toBe("missing")
    end)
    assert_true(run(suite, engine).results[1].passed)
  end)

  it("polls only the assertion callback, not the body or previous actions", function()
    local suite, engine, polls, bodies = SPEC.new(), backend(), 0, 0
    suite.test("poll", function(page)
      bodies = bodies + 1
      page:getByRole("button"):click()
      suite.expect.poll(function() polls = polls + 1; return polls end):toBe(3)
    end)
    local result = run(suite, engine).results[1]
    assert_true(result.passed)
    assert_eq(polls, 3)
    assert_eq(bodies, 1)
    assert_eq(engine.calls, 1)
  end)

  it("runs nested hooks in order and isolates later tests after failure", function()
    local suite, order = SPEC.new(), {}
    suite.beforeEach(function(page) page:evaluate(function() order[#order + 1] = "outer-before" end) end)
    suite.afterEach(function(page) page:evaluate(function() order[#order + 1] = "outer-after" end) end)
    suite.describe("nested", function()
      suite.beforeEach(function(page) page:evaluate(function() order[#order + 1] = "inner-before" end) end)
      suite.afterEach(function(page) page:evaluate(function() order[#order + 1] = "inner-after" end) end)
      suite.test("fails", function(page)
        page:evaluate(function() error("deliberate") end)
        page:evaluate(function() order[#order + 1] = "must-not-run" end)
      end)
    end)
    suite.test("continues", function() suite.expect(1):toBe(1) end)
    local runner = run(suite)
    assert_false(runner.results[1].passed)
    assert_true(runner.results[2].passed)
    assert_eq(order, {"outer-before", "inner-before", "inner-after", "outer-after", "outer-before", "outer-after"})
  end)

  it("times out failed polling, records failure and rejects empty tests", function()
    local suite = SPEC.new()
    suite.test("timeout", function() suite.expect.poll(function() return false end):toBe(true) end)
    suite.test("empty", function() end)
    local runner = run(suite)
    assert_false(runner.results[1].passed)
    assert_true(runner.results[1].duration >= 180)
    assert_false(runner.results[2].passed)
    assert_true(runner.results[2].error:find("no assertions", 1, true) ~= nil)
    assert_error(function() SPEC.new():runner(backend()) end, "empty suite")
    assert_error(function()
      local duplicate = SPEC.new()
      duplicate.test("same", function() end)
      duplicate.test("same", function() end)
    end, "duplicate")
  end)

  it("supports throw, containment and scalar comparisons", function()
    local suite, expect = SPEC.new()
    expect = suite.expect
    suite.test("matchers", function()
      expect(function() error("readonly") end):toThrow("readonly")
      expect({"a", "b"}):toContain("b")
      expect("native GUI"):toContain("GUI")
      expect(3):toBeGreaterThan(2)
      expect(3):toBeLessThan(4)
      expect(false):toBeFalsy()
      expect(true):toBeTruthy()
    end)
    assert_true(run(suite).results[1].passed)
  end)

  it("accepts public timeout values in milliseconds", function()
    local suite = SPEC.new()
    suite.test("bounded poll", function()
      suite.expect.poll(function() return false end, {timeout = 50, message = "ready"}):toBe(true)
    end)
    local result = run(suite).results[1]
    assert_false(result.passed)
    assert_eq(result.duration, 3)
    assert_eq(result.checks[1].name, "ready")
  end)
end)

describe("native E2E page backend", function()
  it("requires a matching real GUI event and never retries a dispatched mouse click", function()
    local clock, clicks = 0, 0
    local button = {valid = true, visible = true, enabled = true, type = "button", caption = "+", name = "target",
      children = {}, style = {}}
    local root = {valid = true, visible = true, enabled = true, children = {button}}
    button.parent = root
    button.get_mod = function() return "fixture" end
    button.add = function() return {valid = true, style = {}, destroy = function() end} end
    game = {simulation = {
      get_widget_position = function() return {x = 1, y = 2} end,
      move_cursor = function() return true end,
      mouse_click = function() clicks = clicks + 1 end,
    }}
    local observed, events = {}, {}
    local engine = PAGE.new({index = 1, gui = {screen = root}}, function(event) events[#events + 1] = event end,
      observed, function() return clock end)
    local target = {kind = "role", role = "button", name = "+"}
    assert_false(engine.click(target, "1:1"))
    clock = 1
    assert_false(engine.click(target, "1:1"))
    observed[1] = {element = button, player_index = 1}
    clock = 2
    assert_false(engine.click(target, "1:1"))
    for tick = 3, 10 do clock = tick; assert_false(engine.click(target, "1:1")) end
    assert_eq(clicks, 1)
    observed[2] = {element = {}, player_index = 1}
    assert_false(engine.click(target, "1:1"))
    observed[3] = {element = button, player_index = 2}
    assert_false(engine.click(target, "1:1"))
    observed[4] = {element = button, player_index = 1}
    assert_true(engine.click(target, "1:1"))
    assert_eq(clicks, 1)
    assert_eq(events[1].type, "located")
    assert_eq(events[2].type, "input")
  end)

  it("keeps locators strict and detects hidden ancestors without capture clocks", function()
    local a = {valid = true, visible = true, enabled = true, type = "button", caption = "+", name = "a", children = {}}
    local b = {valid = true, visible = true, enabled = true, type = "button", caption = "+", name = "b", children = {}}
    local root = {valid = true, visible = false, enabled = true, children = {a, b}}
    a.parent, b.parent = root, root
    local events = {}
    local engine = PAGE.new({index = 1, gui = {screen = root}}, function(event) events[#events + 1] = event end,
      {}, function() return 90000 end, "before")
    assert_eq(engine.read({kind = "role", role = "button"}, "count"), 2)
    assert_error(function() engine.read({kind = "role", role = "button"}, "text") end, "strict")
    assert_false(engine.read({kind = "id", name = "a"}, "visible"))
    assert_false(engine.read({kind = "id", name = "missing"}, "visible"))
    assert_error(function() engine.read({kind = "id", name = "missing"}, "enabled") end, "did not find")
    assert_true(engine.capture("before"))
    assert_true(engine.capture("before"))
    assert_eq(events, {{type = "capture-request", role = "before"}})
    assert_error(function() engine.capture("after") end, "configured")
  end)

  it("continues all cleanup steps after a failing teardown command", function()
    local suite, disposed = SPEC.new(), false
    suite.afterEach(function(page)
      page:evaluate(function() error("capture failure") end)
      page:evaluate(function() disposed = true end)
    end)
    suite.test("body", function() suite.expect(1):toBe(1) end)
    local result = run(suite).results[1]
    assert_false(result.passed)
    assert_true(disposed)
  end)

  it("emits one immediate terminal capture request and validates roles without reading a clock", function()
    local events = {}
    local player = {index = 1}
    local engine = PAGE.new(player, function(event) events[#events + 1] = event end, {},
      function() error("capture must not use an inner clock") end)
    assert_error(function() engine.capture("invalid") end, "role")
    assert_true(engine.capture("after"))
    assert_true(engine.capture("after"))
    assert_eq(events, {{type = "capture-request", role = "after"}})
    assert_error(function() engine.capture("before") end, "one terminal capture")
    assert_error(function() PAGE.new(player, function() end, {}, function() return 0 end, "invalid") end, "configured")
  end)

  it("keeps the final GUI intact after a terminal afterEach screenshot and never replays bodies", function()
    local suite, engine, bodies, disposed = SPEC.new(), backend(), 0, 0
    suite.describe("ordinary", function()
      suite.afterEach(function(page) page:evaluate(function() disposed = disposed + 1 end) end)
      suite.test("first", function() suite.expect(true):toBe(true) end)
    end)
    suite.describe("terminal", function()
      suite.afterEach(function(page) page:screenshot{name = "after"} end)
      suite.test("last", function(page)
        bodies = bodies + 1
        page:getByRole("button"):click()
        suite.expect(page:getByText("1")):toHaveText("1")
      end)
    end)
    local runner = run(suite, engine)
    assert_true(runner.results[1].passed)
    assert_true(runner.results[2].passed)
    assert_eq(engine.captures, {"after"})
    assert_eq(disposed, 1)
    assert_eq(bodies, 1)
    assert_eq(engine.value, "1")
    assert_eq(engine.events[#engine.events - 1].type, "capture-request")
    assert_eq(engine.events[#engine.events].type, "test-end")
    runner:update()
    assert_eq(engine.calls, 1)
    assert_eq(disposed, 1)
    assert_eq(bodies, 1)
  end)

  it("rejects commands and duplicate screenshots after a terminal screenshot before any capture", function()
    for _, later in ipairs({"command", "capture", "assertion"}) do
      local suite, engine, mutated = SPEC.new(), backend(), false
      suite.test("invalid terminal " .. later, function(page)
        suite.expect(true):toBe(true)
        page:screenshot{name = "after"}
        if later == "command" then page:evaluate(function() mutated = true end)
        elseif later == "capture" then page:screenshot{name = "after"}
        else suite.expect(true):toBe(true) end
      end)
      local result = run(suite, engine).results[1]
      assert_false(result.passed)
      assert_true(result.error:find("last queued operation", 1, true) ~= nil)
      assert_eq(engine.captures, {})
      assert_false(mutated)
    end
  end)

  it("fails later hooks explicitly instead of silently skipping their cleanup", function()
    local suite, engine, cleanup = SPEC.new(), backend(), {}
    suite.afterEach(function(page) page:screenshot{name = "after"} end)
    suite.afterEach(function(page)
      page:evaluate(function() cleanup[#cleanup + 1] = "first"; error("cleanup failure") end)
      page:evaluate(function() cleanup[#cleanup + 1] = "second" end)
    end)
    suite.test("invalid cleanup order", function() suite.expect(true):toBe(true) end)
    local result = run(suite, engine).results[1]
    assert_false(result.passed)
    assert_true(result.error:find("hooks cannot follow", 1, true) ~= nil)
    assert_eq(cleanup, {"first", "second"})
    assert_eq(engine.captures, {})
  end)

  it("rejects even an empty later hook and resets terminal validation for the next test", function()
    local suite, engine, hook_calls = SPEC.new(), backend(), 0
    suite.describe("invalid", function()
      suite.afterEach(function() hook_calls = hook_calls + 1 end)
      suite.test("nonterminal process position", function(page)
        suite.expect(true):toBe(true)
        page:screenshot{name = "before"}
      end)
    end)
    suite.test("next test", function(page)
      page:getByRole("button"):click()
      suite.expect(page:getByText("1")):toHaveText("1")
    end)
    local runner = run(suite, engine)
    assert_false(runner.results[1].passed)
    assert_true(runner.results[1].error:find("last queued operation", 1, true) ~= nil)
    assert_true(runner.results[2].passed)
    assert_eq(hook_calls, 1)
    assert_eq(engine.captures, {})
    assert_eq(engine.calls, 1)
  end)

  it("rejects a screenshot before the final test and preserves normal failure cleanup", function()
    local suite, engine, disposed = SPEC.new(), backend(), 0
    suite.describe("not last", function()
      suite.test("snapshot", function(page)
        suite.expect(true):toBe(true)
        page:screenshot{name = "before"}
      end)
    end)
    suite.describe("failure with terminal cleanup", function()
      suite.afterEach(function(page)
        page:evaluate(function() disposed = disposed + 1 end)
        page:screenshot{name = "after"}
      end)
      suite.test("last", function(page) page:evaluate(function() error("ordinary body failure") end) end)
    end)
    local runner = run(suite, engine)
    assert_false(runner.results[1].passed)
    assert_true(runner.results[1].error:find("final test", 1, true) ~= nil)
    assert_false(runner.results[2].passed)
    assert_true(runner.results[2].error:find("ordinary body failure", 1, true) ~= nil)
    assert_eq(disposed, 1)
    assert_eq(engine.captures, {"after"})
  end)
end)
