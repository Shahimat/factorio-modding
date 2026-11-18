local VALUE = require("gui-engine.value")
local BINDING = require("gui-engine.binding")
local STORE = require("gui-engine.store")

describe("gui-engine values and bindings", function()
  it("keeps independent deep snapshots and rejects functions", function()
    local source = {nested = {value = false}}
    local snapshot = VALUE.copy(source)
    source.nested.value = true
    assert_false(snapshot.nested.value)
    assert_false(VALUE.equal(snapshot, source))
    assert_error(function() VALUE.copy({callback = function() end}) end, "serializable")
    assert_error(function() VALUE.copy({number = 0 / 0}) end, "finite")
  end)

  it("makes nested props read-only without modifying the input", function()
    local props = VALUE.readonly({nested = {value = 3}})
    assert_eq(props.nested.value, 3)
    assert_error(function() props.nested.value = 4 end, "read-only")
    assert_error(function() props.other = 4 end, "read-only")
  end)

  it("iterates readonly arrays through ipairs and protects nested iteration values", function()
    local props = VALUE.readonly({items = {{amount = 2}, {amount = 3}}})
    local total, count = 0, 0
    for index, item in ipairs(props.items) do
      count = index
      total = total + item.amount
      assert_error(function() item.amount = 10 end, "read-only")
    end
    assert_eq(count, 2)
    assert_eq(total, 5)
    assert_eq(#props.items, 2)
  end)

  it("does not mistake ordinary object_name data for a LuaObject", function()
    local data = {object_name = "Order", nested = {amount = 1}}
    assert_false(VALUE.is_object(data))
    local snapshot = VALUE.copy(data)
    data.nested.amount = 2
    assert_eq(snapshot.nested.amount, 1)
    assert_error(function() VALUE.readonly(data).nested.amount = 3 end, "read-only")
    assert_error(function() VALUE.copy({object_name = "Order", callback = function() end}) end, "serializable")
  end)

  it("does not accept a table with the obsolete __self marker as a LuaObject", function()
    local data = {__self = io.stdout, nested = {amount = 1}}
    assert_false(VALUE.is_object(data))
    local snapshot = VALUE.copy(data)
    data.nested.amount = 2
    assert_eq(snapshot.nested.amount, 1)
    assert_error(function() VALUE.readonly(data).nested.amount = 3 end, "read-only")
    assert_error(function() VALUE.copy({__self = io.stdout, callback = function() end}) end, "serializable")
  end)

  it("preserves false/nil mapper results and records explicit model sources", function()
    local model = STORE.new({amount = 3})
    local ctx = {get = function() return 3 end, props = {enabled = true}}
    assert_false(BINDING.resolve(BINDING.bind("amount", function() return false end), ctx, model, {}))
    assert_nil(BINDING.resolve(BINDING.bind("amount", function() return nil end), ctx, model, {}))
    local paths = {}
    assert_eq(BINDING.resolve(BINDING.bind(model:ref({"amount"}), tostring), ctx, model, paths), "3")
    assert_eq(paths[1], {"amount"})
    assert_eq(paths.snapshots[1], {value = 3})
    assert_error(function() BINDING.props({value = BINDING.bind("amount")}) end, "component props")
  end)
end)
