local STORE = require("gui-engine.store")

describe("gui-engine observable storage facade", function()
  it("writes the original model and notifies overlapping paths only", function()
    local data = {orders = {[7] = {amount = 1}}, other = 0}
    local model = STORE.new(data)
    local calls = 0
    local stop = model:subscribe({"orders", 7, "amount"}, function() calls = calls + 1 end)
    model:set({"other"}, 2)
    assert_eq(calls, 0)
    assert_true(model:set({"orders", 7, "amount"}, 4))
    assert_eq(data.orders[7].amount, 4)
    assert_eq(calls, 1)
    assert_false(model:set({"orders", 7, "amount"}, 4))
    assert_eq(calls, 1)
    model:set({"orders"}, {[7] = {amount = 5}})
    assert_eq(calls, 2)
    stop()
    model:set({"orders", 7, "amount"}, 6)
    assert_eq(calls, 2)
  end)

  it("requires explicit notification for direct writes and returns snapshots", function()
    local data = {nested = {amount = 1}}
    local model = STORE.new(data)
    local calls = 0
    model:subscribe({}, function() calls = calls + 1 end)
    local copy = model:get({"nested"})
    copy.amount = 9
    assert_eq(data.nested.amount, 1)
    data.nested.amount = 8
    assert_eq(calls, 0)
    model:notify({"nested", "amount"})
    assert_eq(calls, 1)
    model:set({}, {replacement = true})
    assert_eq(data, {replacement = true})
  end)

  it("rejects unsupported paths and nonserializable values", function()
    local model = STORE.new({scalar = 1})
    assert_error(function() model:set({"scalar", "child"}, 2) end, "crosses a scalar")
    assert_error(function() model:ref("scalar") end, "array")
    assert_error(function() model:set({"scalar"}, function() end) end, "serializable")
  end)
end)
