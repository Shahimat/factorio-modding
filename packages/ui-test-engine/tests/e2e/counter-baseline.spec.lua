local FIXTURE = "shm-ui-test-fixture"
local OPTIONS = require("run-options")
local suite = require("spec").new({name = "counter"})
local test, expect = suite.test, suite.expect

suite.afterEach(function(page) page:screenshot({name = "before"}) end)
test("initial counter state for the baseline PNG", function(page)
  page:evaluate(function() remote.call(FIXTURE, "open", page.playerIndex, not OPTIONS.negative) end)
  expect(page:getByTestId("counter")):toHaveText("Clicks: 0")
  expect(page:getByTestId("counter")):toBeVisible()
end)

return suite
