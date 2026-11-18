local BINDING = require("gui-engine.binding")
local STORE = require("gui-engine.store")

local function context(state, props)
  return {
    props = props or {},
    get = function(_, name) return state[name] end,
  }
end

describe("gui-engine bindings", function()
  it("bind and prop validate sources and keep declarative shape", function()
    local ref = STORE.ref({"orders", 1, "amount"})
    assert_eq(BINDING.bind("amount").source, "amount")
    assert_eq(BINDING.bind(ref).source, ref)
    assert_eq(BINDING.bind("amount", function(value) return value + 1 end).map ~= nil, true)
    assert_eq(BINDING.prop("label").scope, "props")
    assert_error(function() BINDING.bind({kind = "other"}) end, "state name or store.ref")
    assert_error(function() BINDING.bind("amount", "not-a-function") end, "mapper")
    assert_error(function() BINDING.prop(7) end, "prop name")
  end)

  it("resolve reads store refs, state and props, applies mappers and records dependencies", function()
    local data = {orders = {amount = 3}}
    local model = STORE.new(data)
    local state = {title = "T"}
    local ctx = context(state, {label = "L"})
    local paths = {}
    local item = {
      total = BINDING.bind(STORE.ref({"orders", "amount"}), function(value) return value * 2 end),
      caption = BINDING.prop("label"),
      heading = BINDING.bind("title"),
      plain = "x",
      nested = {deep = BINDING.bind(STORE.ref({"orders"}))},
    }
    local result = BINDING.resolve(item, ctx, model, paths)
    assert_eq(result.total, 6)
    assert_eq(result.caption, "L")
    assert_eq(result.heading, "T")
    assert_eq(result.plain, "x")
    assert_eq(result.nested.deep, {amount = 3})
    assert_eq(#paths, 2)
    assert_eq(#paths.snapshots, 2)
    local values = {}
    for _, snapshot in ipairs(paths.snapshots) do
      values[#values + 1] = type(snapshot.value) == "number" and snapshot.value or snapshot.value.amount
    end
    table.sort(values)
    assert_eq(values, {3, 3})
  end)

  it("resolve deduplicates repeated dependencies across renders", function()
    local data = {amount = 1}
    local model = STORE.new(data)
    local ctx = context({})
    local paths = {}
    local item = {v = BINDING.bind(STORE.ref({"amount"}))}
    BINDING.resolve(item, ctx, model, paths)
    BINDING.resolve(item, ctx, model, paths)
    assert_eq(#paths, 1)
    assert_eq(#paths.snapshots, 1)
  end)

  it("props reject bind descriptors and are copied", function()
    local props = BINDING.props({label = "L", nested = {n = 1}})
    assert_eq(props, {label = "L", nested = {n = 1}})
    assert_error(function() BINDING.props({bad = BINDING.bind("x")}) end, "component props")
    assert_error(function() BINDING.props({bad = {deep = BINDING.prop("x")}}) end, "component props")
    assert_eq(next(BINDING.props(nil)), nil)
  end)

  it("sources snapshot current model values for cache comparison", function()
    local data = {a = 1}
    local model = STORE.new(data)
    local paths = {}
    local item = {v = BINDING.bind(STORE.ref({"a"}))}
    BINDING.resolve(item, context({}), model, paths)
    local sources = BINDING.sources(paths, model)
    assert_eq(#sources, 1)
    assert_eq(sources[1].value, 1)
    model:set({"a"}, 2)
    assert_eq(BINDING.sources(paths, model)[1].value, 2)
  end)
end)
