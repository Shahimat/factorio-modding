local FIXTURE = "shm-ui-test-fixture"
local OPTIONS = require("run-options")
local suite = require("spec").new({name = "counter"})
local test, expect = suite.test, suite.expect

-- A separate clean process captures the initial state and runs no main tests.
-- The screenshot lives in teardown like the main spec: a failed step does not cancel the capture.
suite.afterEach(function(page) page:screenshot({name = "before"}) end)
test("initial counter state for the baseline PNG", function(page)
  page:evaluate(function() remote.call(FIXTURE, "open", page.playerIndex, not OPTIONS.negative) end)
  expect(page:getByTestId("counter")):toHaveText("Clicks: 0")
  expect(page:getByTestId("counter")):toBeVisible()
end)

return suite
