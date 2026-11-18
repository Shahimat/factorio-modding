local OPTIONS = require("run-options")
local FIXTURE = "shm-ui-test-fixture"
local suite = require("spec").new({name = "counter"})
local test, expect = suite.test, suite.expect

-- The screenshot lives in afterEach: after a failed step the test queue is replaced by teardown,
-- so the terminal capture still reaches the OUTER host — a negative run gives a PNG, not a timeout.
suite.afterEach(function(page) page:screenshot({name = "after"}) end)

-- Engine self-test: the real fixture button; handlers are never invoked directly.
test("a real button click delivers on_gui_click and updates the caption", function(page)
  page:evaluate(function() remote.call(FIXTURE, "open", page.playerIndex, not OPTIONS.negative) end)
  expect(page:getByTestId("counter")):toHaveText("Clicks: 0")
  page:getByRole("button", {name = "CLICK-UI"}):click()
  expect(page:getByTestId("counter")):toHaveText("Clicks: 1")
  expect(page:getByTestId("counter")):toBeVisible()
  page:evaluate(function()
    local state = remote.call(FIXTURE, "state", page.playerIndex)
    expect(state.clicks, "native click count"):toBe(1)
    expect(state.event_name, "native GUI event identity"):toBe(defines.events.on_gui_click)
  end)
end)

return suite
