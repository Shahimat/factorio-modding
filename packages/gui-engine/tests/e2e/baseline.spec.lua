local OPTIONS = require("run-options")
local FIXTURE = "shm-gui-engine-examples"
local suite = require("spec").new({name = "gui-engine"})
local test, expect = suite.test, suite.expect

-- A separate clean process captures the initial state and runs no main tests.
test("initial GUI state for the baseline PNG", function(page)
  page:evaluate(function() remote.call(FIXTURE, "reset", page.playerIndex, not OPTIONS.negative) end)
  expect(page:getByTestId("shm_count_value")):toHaveText("Clicks: 0")
  expect(page:getByTestId("shm_count_value")):toBeVisible()
  page:screenshot({name = "before"})
end)

return suite
