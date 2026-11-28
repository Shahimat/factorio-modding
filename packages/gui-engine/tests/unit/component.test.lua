local COMPONENT = require("gui-engine.component")
local BINDING = require("gui-engine.binding")
local VALUE = require("gui-engine.value")
local STORE = require("gui-engine.store")
local FAKE = require("gui-engine.tests.unit.support.fake_gui")

local function fixture(definitions, data)
  local registry = {}
  for name, definition in pairs(definitions) do COMPONENT.define(registry, name, definition) end
  local adapter, host = FAKE.new()
  local state = COMPONENT.state()
  local engine = COMPONENT.new(state, data or {}, adapter, registry)
  return engine, state, adapter, host, registry
end

local function counter()
  return {
    state = {count = 0, nested = {value = 1}},
    view = {type = "button", caption = BINDING.bind("count", tostring), on_click = "increment"},
    actions = {increment = function(ctx) ctx:set("count", ctx:get("count") + 1) end},
  }
end

local function composed()
  return {
    Item = {
      props = {value = 0}, state = {own = 0},
      render = function(ctx) return {type = "label", caption = tostring(ctx.props.value + ctx:get("own"))} end,
    },
    Root = {
      state = {p1 = 1, p2 = 2, p3 = 3, reverse = false, show = true},
      render = function(ctx)
        local second = {component = "Item", key = "c2", props = {value = ctx:get("p1") + ctx:get("p2")}}
        local third = {component = "Item", key = "c3", props = {value = ctx:get("p3")}}
        local children = ctx:get("reverse") and {third, second} or {second, third}
        if not ctx:get("show") then children = {second} end
        return {type = "flow", children = children}
      end,
    },
  }
end

describe("gui-engine components", function()
  it("isolates instances and rejects another player's or forged GUI event", function()
    local engine, state, _, host = fixture({Counter = counter()})
    local first = engine:mount(host, "Counter", {key = "first"})
    local second = engine:mount(host, "Counter", {key = "second"})
    local element = engine:element(first)
    assert_false(engine:dispatch("on_gui_click", {element = element, player_index = 2}))
    assert_eq(engine:context(first):get("count"), 0)
    assert_true(engine:dispatch("on_gui_click", {element = element, player_index = 1}))
    assert_eq(engine:context(first):get("count"), 1)
    assert_eq(engine:context(second):get("count"), 0)
    assert_eq(element.caption, "1")
    engine:context(first):set("nested", {value = 9})
    assert_eq(engine:context(second):get("nested"), {value = 1})
    local forged = {object_name = "LuaGuiElement", valid = true, tags = VALUE.copy(element.tags)}
    assert_false(engine:dispatch("on_gui_click", {element = forged, player_index = 1}))
    assert_eq(state.instances[first].renders, 3)
  end)

  it("writes static properties at creation and again only when their version changes", function()
    local Root = {
      state = {version = 1},
      render = function(ctx)
        return {type = "choose-elem-button", elem_type = "item",
          static = {elem_filters = {"iron-plate", "copper-plate"}}, static_version = ctx:get("version")}
      end,
    }
    local engine, _, _, host = fixture({Root = Root})
    local id = engine:mount(host, "Root", {key = "static"})
    local element = engine:element(id)
    assert_eq(VALUE.copy(element.elem_filters), {"iron-plate", "copper-plate"})
    -- Later writes land in a side store, so they can be counted: a key
    -- already present in a plain table does not fire __newindex.
    local values = {}
    rawset(element, "elem_filters", nil)
    local writes = 0
    setmetatable(element, {__index = values, __newindex = function(_, key, value)
      if key == "elem_filters" then writes = writes + 1 end
      values[key] = value
    end})
    -- Plain passes leave the heavy value alone: it is not diffed.
    engine:refresh()
    engine:context(id):set("version", 1)
    engine:refresh()
    assert_eq(writes, 0)
    -- A new version rewrites the value on the same element, once.
    engine:context(id):set("version", 2)
    assert_true(engine:element(id) == element)
    assert_eq(writes, 1)
    assert_eq(VALUE.copy(element.elem_filters), {"iron-plate", "copper-plate"})
    engine:refresh()
    assert_eq(writes, 1)
    -- A recreated element gets the static value again.
    element.valid = false
    engine:refresh()
    local recreated = engine:element(id)
    assert_false(recreated == element)
    assert_eq(VALUE.copy(recreated.elem_filters), {"iron-plate", "copper-plate"})
    assert_error(function()
      local other = engine:mount(host, "Root", {key = "static-broken"})
      engine:context(other):set("version", nil)
    end, "static needs a table and a static_version")
  end)

  it("renders C1 and C2 after P1 changes, retaining C3 and keyed instances on reorder", function()
    local engine, state, _, host = fixture(composed())
    local root = engine:mount(host, "Root", {key = "root"})
    local c2, c3 = state.instances[root].children[1], state.instances[root].children[2]
    local original = engine:element(c3)
    engine:context(root):set("p1", 8)
    assert_eq(state.instances[root].renders, 2)
    assert_eq(state.instances[c2].renders, 2)
    assert_eq(state.instances[c3].renders, 1)
    assert_true(engine:element(c3) == original)
    engine:context(c3):set("own", 4)
    assert_eq(original.caption, "7")
    assert_eq(state.instances[root].renders, 2)
    engine:context(root):set("reverse", true)
    assert_eq(state.instances[root].children, {c3, c2})
    assert_true(engine:element(c3) == original)
    assert_eq(engine:context(c3):get("own"), 4)
  end)

  it("blocks render at a closed root and compares child-local state on reopening", function()
    local engine, state, adapter, host = fixture(composed())
    local root = engine:mount(host, "Root", {key = "root"})
    local c2, c3 = state.instances[root].children[1], state.instances[root].children[2]
    engine:close(root)
    local writes, root_renders = adapter.writes, state.instances[root].renders
    engine:context(c2):set("own", 10)
    engine:context(c2):set("own", 20)
    assert_eq(adapter.writes, writes)
    assert_eq(state.instances[root].renders, root_renders)
    assert_eq(state.instances[c2].renders, 1)
    engine:open(root)
    assert_eq(state.instances[root].renders, root_renders)
    assert_eq(state.instances[c2].renders, 2)
    assert_eq(state.instances[c3].renders, 1)
    assert_eq(engine:element(c2).caption, "23")
    assert_nil(state.instances[c2].dirty)
  end)

  it("keeps component event subscriptions active while hidden and removes them on disposal", function()
    local counts = {created = 0, destroyed = 0}
    local definition = counter()
    definition.on_create = function(ctx)
      counts.created = counts.created + 1
      ctx:set("count", 4)
    end
    definition.on_destroy = function(ctx)
      counts.destroyed = counts.destroyed + 1
      assert_eq(ctx:get("count"), 5)
    end
    definition.events = {platform_arrived = "increment"}
    local engine, _, adapter, host = fixture({Counter = definition})
    local id = engine:mount(host, "Counter", {key = "counter"})
    engine:close(id)
    local writes = adapter.writes
    engine:dispatch("platform_arrived", {})
    assert_eq(engine:context(id):get("count"), 5)
    assert_eq(adapter.writes, writes)
    engine:open(id)
    assert_eq(engine:element(id).caption, "5")
    assert_eq(counts.created, 1)
    local old = engine:context(id)
    engine:destroy(id)
    assert_eq(counts.destroyed, 1)
    assert_false(engine:dispatch("platform_arrived", {}))
    assert_error(function() old:set("count", 9) end, "no longer exists")
  end)

  it("restores records and events read-only, without constructors, renders or GUI calls", function()
    local created = 0
    local definition = counter()
    definition.on_create = function() created = created + 1 end
    definition.events = {pulse = "increment"}
    local model = {shared = 2}
    local engine, state, adapter, host, registry = fixture({Counter = definition}, model)
    local id = engine:mount(host, "Counter", {key = "counter"})
    engine:context(id):set("count", 7)
    engine:close(id)
    local saved = VALUE.copy(state)
    local before = VALUE.copy(saved)
    local writes = adapter.writes
    local restored = COMPONENT.new(saved, model, adapter, registry)
    -- The table-double contains parent/children cycles; the plain harness comparator does not walk them.
    assert_true(VALUE.equal(saved, before))
    assert_eq(adapter.writes, writes)
    assert_eq(created, 1)
    restored:dispatch("pulse", {})
    assert_eq(restored:context(id):get("count"), 8)
    assert_eq(adapter.writes, writes)
    restored:open(id)
    assert_eq(restored:element(id).caption, "8")
    assert_eq(created, 1)
  end)

  it("observes explicit storage refs, including replacement of their parent table", function()
    local model = {order = {count = 1}}
    local definition = {
      props = {amount = 0},
      render = function(ctx) return {type = "label", caption = tostring(ctx.props.amount)} end,
    }
    local engine, state, _, host = fixture({Label = definition}, model)
    local id = engine:mount(host, "Label", {key = "label", props = {amount = engine.store:ref({"order", "count"})}})
    engine.store:set({"order"}, {count = 4})
    assert_eq(engine:element(id).caption, "4")
    assert_eq(state.instances[id].renders, 2)
    model.order.count = 6
    assert_eq(engine:element(id).caption, "4")
    engine.store:notify({"order", "count"})
    assert_eq(engine:element(id).caption, "6")
  end)

  it("tracks view bindings and catches model changes made by a child constructor", function()
    local definitions = {
      Child = {
        on_create = function(ctx) ctx:store():set({"amount"}, 5) end,
        view = {type = "label", caption = "child"},
      },
      Root = {
        view = {type = "flow", children = {
          {type = "label", caption = BINDING.bind(STORE.ref({"amount"}), tostring)},
          {component = "Child", key = "child"},
        }},
      },
    }
    local engine, _, _, host = fixture(definitions, {amount = 1})
    local id = engine:mount(host, "Root", {key = "root"})
    assert_eq(engine:element(id).children[1].caption, "5")
  end)

  it("removes child subscriptions and reconstructs externally destroyed native elements", function()
    local definitions = composed()
    local destroyed = 0
    definitions.Item.on_destroy = function() destroyed = destroyed + 1 end
    definitions.Item.events = {pulse = "hit"}
    definitions.Item.actions = {hit = function(ctx) ctx:set("own", ctx:get("own") + 1) end}
    local engine, state, adapter, host = fixture(definitions)
    local id = engine:mount(host, "Root", {key = "root"})
    local removed = state.instances[id].children[2]
    engine:context(id):set("show", false)
    assert_nil(state.instances[removed])
    assert_eq(destroyed, 1)
    engine:dispatch("pulse", {})
    local survivor = state.instances[id].children[1]
    local count = engine:context(survivor):get("own")
    adapter.destroy(engine:element(id))
    engine:refresh()
    assert_true(engine:element(id).valid)
    assert_eq(engine:context(survivor):get("own"), count)
    assert_eq(destroyed, 1)
  end)

  it("rejects inheritance and state mutation from render", function()
    assert_error(function()
      COMPONENT.define({}, "Derived", {extends = "Base", view = {type = "flow"}})
    end, "inheritance")
    local engine, _, _, host = fixture({
      Bad = {state = {count = 0}, render = function(ctx)
        ctx:set("count", 1)
        return {type = "flow"}
      end},
    })
    assert_error(function() engine:mount(host, "Bad", {key = "bad"}) end, "must not mutate")
  end)

  it("delivers child outputs to the parent's named action without sharing mutable props", function()
    local definitions = {
      Child = {
        state = {count = 0},
        view = {type = "button", caption = BINDING.prop("label"), on_click = "send"},
        actions = {send = function(ctx) ctx:emit("changed", {amount = 7}) end},
      },
      Parent = {
        state = {received = 0},
        render = function(ctx)
          return {type = "flow", children = {{
            component = "Child", key = "child", props = {label = tostring(ctx:get("received"))},
            on = {changed = "receive"},
          }}}
        end,
        actions = {receive = function(ctx, event) ctx:set("received", event.payload.amount) end},
      },
    }
    local engine, state, _, host = fixture(definitions)
    local root = engine:mount(host, "Parent", {key = "root"})
    local child = state.instances[root].children[1]
    engine:dispatch("on_gui_click", {player_index = 1, element = engine:element(child)})
    assert_eq(engine:context(root):get("received"), 7)
    assert_eq(engine:element(child).caption, "7")
    assert_eq(engine:context(child):get("count"), 0)
    assert_error(function() engine:context(child).props.label = "changed" end, "read-only")
  end)

  it("scopes player events and lets the component filter world events by its own props", function()
    local definition = {
      props = {platform = 0}, state = {arrivals = 0},
      view = {type = "label", caption = BINDING.bind("arrivals", tostring)},
      events = {arrival = "arrive", player_action = "count"},
      actions = {
        arrive = function(ctx, event)
          if ctx.props.platform == event.platform then ctx:set("arrivals", ctx:get("arrivals") + 1) end
        end,
        count = function(ctx) ctx:set("arrivals", ctx:get("arrivals") + 1) end,
      },
    }
    local engine, _, _, first_host = fixture({Platform = definition})
    local _, second_host = FAKE.new(2)
    local first = engine:mount(first_host, "Platform", {key = "same", props = {platform = 10}})
    local second = engine:mount(second_host, "Platform", {key = "same", props = {platform = 20}})
    engine:dispatch("player_action", {player_index = 1})
    engine:dispatch("arrival", {platform = 20})
    assert_eq(engine:context(first):get("arrivals"), 1)
    assert_eq(engine:context(second):get("arrivals"), 1)
  end)

  it("treats a changed key of a delegated root component as a new instance", function()
    local definitions = {
      Counter = counter(),
      Wrapper = {
        state = {key = "first"},
        render = function(ctx) return {component = "Counter", key = ctx:get("key")} end,
      },
    }
    local engine, state, _, host = fixture(definitions)
    local root = engine:mount(host, "Wrapper", {key = "root"})
    local first = state.instances[root].children[1]
    engine:context(first):set("count", 9)
    engine:context(root):set("key", "second")
    local second = state.instances[root].children[1]
    assert_false(first == second)
    assert_nil(state.instances[first])
    assert_eq(engine:context(second):get("count"), 0)
  end)

  it("restores sibling order when a child's creation-only direction changes under a cached parent", function()
    local definitions = {
      Switch = {
        state = {vertical = true},
        render = function(ctx) return {type = "flow", direction = ctx:get("vertical") and "vertical" or "horizontal"} end,
      },
      Counter = counter(),
      Parent = {view = {type = "flow", children = {
        {component = "Switch", key = "first"}, {component = "Counter", key = "second"},
      }}},
    }
    local engine, state, _, host = fixture(definitions)
    local root = engine:mount(host, "Parent", {key = "root"})
    local first, second = state.instances[root].children[1], state.instances[root].children[2]
    local old_first, old_second = engine:element(first), engine:element(second)
    engine:context(first):set("vertical", false)
    assert_false(engine:element(first) == old_first)
    assert_true(engine:element(second) == old_second)
    assert_true(engine:element(root).children[1] == engine:element(first))
    assert_true(engine:element(root).children[2] == old_second)
    assert_eq(state.instances[root].renders, 1)
  end)

  it("restores an externally destroyed native leaf only after opening its retained parent", function()
    local creates = 0
    local definition = {
      state = {amount = 5}, on_create = function() creates = creates + 1 end,
      view = {type = "flow", children = {
        {type = "button", key = "leaf", caption = "leaf"}, {type = "label", key = "sibling", caption = "sibling"},
      }},
    }
    local engine, _, adapter, host = fixture({Root = definition})
    local id = engine:mount(host, "Root", {key = "root"})
    local native_root = engine:element(id)
    local leaf, sibling = native_root.children[1], native_root.children[2]
    engine:close(id)
    adapter.destroy(leaf)
    local before = adapter.creates
    engine:refresh()
    assert_eq(adapter.creates, before)
    engine:open(id)
    assert_true(engine:element(id) == native_root)
    assert_false(native_root.children[1] == leaf)
    assert_true(native_root.children[2] == sibling)
    assert_eq(engine:context(id):get("amount"), 5)
    assert_eq(creates, 1)
  end)

  it("window api mounts per player, toggles and links the drag target", function()
    local Root = {
      view = {
        type = "frame", name = "shm_win", direction = "vertical",
        children = {
          { type = "empty-widget", name = "shm_win_drag", style = "draggable_space_header" },
          { type = "label", caption = "body" },
        },
      },
    }
    local engine, _, adapter, host = fixture({Root = Root})
    local args = { player_index = 1, host = host, name = "Root", key = "win",
      props = { width = 400 }, center = false, drag = "shm_win_drag" }
    engine:open_window(args)
    assert_eq(#host.children, 1)
    assert_true(engine:window_open("win"))
    local frame = engine:window_element("win")
    assert_true(frame.children[1].drag_target == frame)
    engine:close_window("win")
    assert_false(engine:window_open("win"))
    engine:toggle_window(args)
    assert_true(engine:window_open("win"))
    assert_eq(#host.children, 1)
    -- Windows are isolated per key; the key embeds the player index.
    assert_false(engine:window_open("other"))
  end)

  it("window location save and restore keeps the shift policy honest", function()
    local Root = { view = { type = "flow", name = "shm_shift_win", children = {
      { type = "label", caption = "body" },
    } } }
    local engine, _, adapter, host = fixture({Root = Root})
    local args = { player_index = 1, host = host, name = "Root", key = "shift", props = {} }
    engine:open_window(args)
    local frame = engine:window_element("shift")
    frame.location = { x = 0, y = 0 }
    assert_false(engine:window_location_saved("shift"))
    engine:window_location_save("shift")
    frame.location = { x = 200, y = 200 }
    assert_true(engine:window_location_saved("shift"))
    engine:window_location_restore("shift")
    assert_false(engine:window_location_saved("shift"))
    assert_true(frame.location.x == 0 and frame.location.y == 0)
  end)

  it("a failed style patch is cleaned up so the next pass recreates the node", function()
    local engine, _, adapter, host = fixture({Broken = {
      view = {type = "flow", direction = "vertical", style_mods = {horizontal_spacing = 4}},
    }})
    -- Factorio rejects a spacing property on the wrong flow direction; the
    -- patch dies after adapter.create already attached the element.
    local real_patch = adapter.patch
    local patch_calls = 0
    adapter.patch = function(...)
      patch_calls = patch_calls + 1
      if patch_calls == 1 then
        error("Expected Table or Flow or HorizontalFlow style type but was VerticalFlow")
      end
      return real_patch(...)
    end
    local mount_ok = pcall(function() engine:mount(host, "Broken", {key = "root"}) end)
    assert_false(mount_ok)
    -- The half-built element must not linger in the host: the next pass
    -- recreates the node instead of colliding with its name.
    assert_eq(#host.children, 0)
    engine:refresh()
    assert_eq(#host.children, 1)
    assert_eq(adapter.creates, 2)
  end)

  it("a renamed keyed child is disposed before its replacement is created", function()
    local Parent = {
      state = {next = false},
      render = function(ctx)
        local key = ctx:get("next") and "replaced" or "original"
        return {type = "flow", children = {
          {component = "Named", key = key},
        }}
      end,
    }
    local engine, _, adapter, host = fixture({Parent = Parent, Named = {
      view = {type = "label", name = "shm_fixed_name", caption = "instance"},
    }})
    local sequence = {}
    local real_create = adapter.create
    adapter.create = function(host_element, options)
      sequence[#sequence + 1] = "create:" .. tostring(options.name)
      return real_create(host_element, options)
    end
    local real_destroy = adapter.destroy
    adapter.destroy = function(element)
      if element and element.valid then sequence[#sequence + 1] = "destroy:" .. tostring(element.name) end
      return real_destroy(element)
    end
    local id = engine:mount(host, "Parent", {key = "root"})
    assert_eq(#host.children, 1)
    sequence = {}
    engine:context(id):set("next", true)
    -- The replacement keeps the same explicit element name: creating it
    -- before disposing the predecessor would collide in Factorio.
    assert_eq(sequence[1], "destroy:shm_fixed_name")
    assert_eq(sequence[2], "create:shm_fixed_name")
    assert_eq(#host.children, 1)
  end)

  it("disposes recreated kept children before an earlier sibling takes the name of a later one", function()
    local Parent = {
      state = {names = {"a", "b", "c"}},
      render = function(ctx)
        local children = {}
        for index, name in ipairs(ctx:get("names")) do
          children[index] = {type = "label", name = "shm_pick_" .. name, caption = name}
        end
        return {type = "flow", children = children}
      end,
    }
    local engine, _, adapter, host = fixture({Parent = Parent})
    local sequence = {}
    local real_create = adapter.create
    -- Factorio refuses a second element with the same name in one parent.
    adapter.create = function(parent, options)
      for _, child in ipairs(parent.children) do
        assert_false(child.valid and child.name == options.name)
      end
      sequence[#sequence + 1] = "create:" .. options.name
      return real_create(parent, options)
    end
    local real_destroy = adapter.destroy
    adapter.destroy = function(element)
      if element and element.valid then sequence[#sequence + 1] = "destroy:" .. tostring(element.name) end
      return real_destroy(element)
    end
    local id = engine:mount(host, "Parent", {key = "root"})
    sequence = {}
    -- The first picked planet is removed: "b" shifts to the first positional
    -- key and must be recreated under the name the second key still holds.
    engine:context(id):set("names", {"b", "c"})
    assert_eq(table.concat(sequence, ","), "destroy:shm_pick_a,destroy:shm_pick_b,destroy:shm_pick_c,create:shm_pick_b,create:shm_pick_c")
    local children = engine:element(id).children
    assert_eq(#children, 2)
    assert_eq(children[1].caption, "b")
    assert_eq(children[2].caption, "c")
  end)

  it("resets a root whose render failed, refreshes the other roots and rebuilds it on the next pass", function()
    local destroyed, created = 0, 0
    local definitions = {
      Fragile = {
        state = {armed = false},
        events = {explode = "arm"},
        actions = {arm = function(ctx) ctx:set("armed", true) end},
        render = function(ctx)
          if ctx:get("armed") then error("render failed on purpose") end
          return {type = "flow", children = {
            {type = "label", name = "shm_leaf", caption = "leaf"},
            {component = "Plain", key = "child"},
          }}
        end,
      },
      Plain = {
        on_create = function() created = created + 1 end,
        on_destroy = function() destroyed = destroyed + 1 end,
        view = {type = "label", name = "shm_plain", caption = "plain"},
      },
      Steady = {
        state = {note = "old"}, events = {explode = "note"},
        actions = {note = function(ctx) ctx:set("note", "new") end},
        render = function(ctx) return {type = "label", caption = ctx:get("note")} end,
      },
    }
    local engine, state, adapter, host = fixture(definitions)
    local fragile = engine:mount(host, "Fragile", {key = "fragile"})
    local steady = engine:mount(host, "Steady", {key = "steady"})
    local frame = engine:element(fragile)
    local plain = state.instances[fragile].children[1]
    -- A native child no node knows about, like one left by an interrupted
    -- reconciliation or added by the mod itself.
    adapter.create(frame, {type = "label", name = "shm_stray"})
    assert_eq(#frame.children, 3)
    -- One transaction changes both roots; the render of one of them dies.
    assert_error(function() engine:dispatch("explode", {}) end, "render failed on purpose")
    -- The other root had its turn in the same pass.
    assert_eq(engine:element(steady).caption, "new")
    -- The broken root keeps its frame; everything inside is gone.
    assert_true(engine:element(fragile) == frame)
    assert_eq(#frame.children, 0)
    assert_nil(state.instances[plain])
    assert_eq(destroyed, 1)
    -- The next pass rebuilds the tree from scratch.
    local ok = pcall(function() engine:context(fragile):set("armed", false) end)
    assert_true(ok)
    assert_eq(#frame.children, 2)
    assert_eq(frame.children[1].caption, "leaf")
    assert_eq(created, 2)
    assert_eq(state.instances[fragile].children[1] ~= nil, true)
    assert_eq(engine:element(state.instances[fragile].children[1]).caption, "plain")
    assert_eq(engine:element(steady).caption, "new")
  end)
end)
