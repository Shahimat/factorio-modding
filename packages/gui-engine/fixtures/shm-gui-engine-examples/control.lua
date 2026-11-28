local GUI = require("gui-engine.init")
local COUNTER = require("components.counter")
local PAIR = require("components.value_pair")
local OBSERVER = require("components.event_counter")
local NATIVE = require("components.native")

local engine

COUNTER.register(GUI)
PAIR.register(GUI)
OBSERVER.register(GUI)
NATIVE.register(GUI)

-- ASCII captions здесь — технические locator-маркеры теста, не локаль production-мода.
GUI.define("ExamplesRoot", {
  props = {p1 = 0, p2 = 0, p3 = 0, enabled = true},
  state = {show_observer = true, broken = false},
  events = {on_gui_closed = "closed", on_gui_opened = "opened", engine_explode = "arm"},
  render = function(ctx)
    -- The recovery test arms this flag: the next render fails on purpose.
    if ctx:get("broken") then error("ENGINE-BOOM") end
    local children = {
      {type = "label", key = "marker", caption = "UI-PROBE", style_mods = {font_color = {1, 0, 1}}},
      {component = "Counter", key = "left", props = {
        prefix = "Clicks: ", value_name = "shm_count_value",
        probe = true, enabled = ctx.props.enabled, button_caption = "ENGINE-COUNT",
        zero_style = "shm-gui-example-zero", active_style = "shm-gui-example-active",
      }},
      {component = "Counter", key = "right", props = {prefix = "Other: ", value_name = "shm_other_value"}},
      {component = "ValuePair", key = "c2", props = {first = ctx.props.p1, second = ctx.props.p2, prefix = "C2: "}},
      {component = "ValuePair", key = "c3", props = {first = ctx.props.p3, prefix = "C3: "}},
      {type = "flow", key = "controls", direction = "horizontal", children = {
        {type = "button", caption = "ENGINE-P1", on_click = "change_prop"},
        {type = "button", caption = "ENGINE-REMOVE", on_click = "remove_observer"},
      }},
      {type = "button", key = "close", caption = "ENGINE-CLOSE", on_click = "close"},
    }
    if ctx:get("show_observer") then children[#children + 1] = {component = "EventCounter", key = "observer"} end
    return {
      type = "frame", name = "shm_gui_examples", direction = "vertical", location = {8, 4},
      style_mods = {width = 280, padding = 4}, children = children,
    }
  end,
  actions = {
    change_prop = function(ctx) ctx:store():set({"p1"}, ctx.props.p1 + 1) end,
    remove_observer = function(ctx) ctx:set("show_observer", false) end,
    arm = function(ctx) ctx:set("broken", true) end,
    close = function(ctx)
      ctx:store():set({"closed"}, true)
      ctx:close()
    end,
    closed = function(ctx, event)
      if event.element == ctx:element() then
        ctx:store():set({"closed"}, true)
        ctx:close()
      end
    end,
    opened = function(ctx, event)
      if event.element == ctx:element() then
        ctx:store():set({"closed"}, false)
        ctx:open()
      end
    end,
  },
})

local function attach()
  engine = GUI.new(storage.gui_engine, storage.model)
end

local function initialize()
  storage.gui_engine = GUI.create_state()
  storage.model = {p1 = 1, p2 = 2, p3 = 3, observer_created = 0, observer_destroyed = 0, observer_events = 0}
  storage.roots = {}
  storage.api_roots = {}
  storage.openers = {}
  attach()
end

script.on_init(initialize)

script.on_load(function()
  if storage.gui_engine then attach() end
end)

script.on_event(defines.events.on_gui_click, function(event)
  if not engine then return end
  if event.element and event.element.valid and event.element.name == "shm_gui_examples_open" then
    engine.store:set({"closed"}, false)
    engine:open(assert(storage.roots[event.player_index]))
  else
    engine:dispatch("on_gui_click", event)
  end
end)
script.on_event(defines.events.on_tick, function(event) if engine then engine:dispatch("on_tick", event) end end)
script.on_event(defines.events.on_gui_closed, function(event) if engine then engine:dispatch("on_gui_closed", event) end end)
script.on_event(defines.events.on_gui_opened, function(event) if engine then engine:dispatch("on_gui_opened", event) end end)

local function children(root)
  local result = {}
  for _, id in ipairs(storage.gui_engine.instances[root].children) do
    local record = storage.gui_engine.instances[id]
    result[record.key] = record
  end
  return result
end

local function dispose()
  local roots = {}
  for id in pairs(storage.gui_engine.roots) do roots[#roots + 1] = id end
  table.sort(roots)
  for _, id in ipairs(roots) do engine:destroy(id) end
  for _, opener in pairs(storage.openers) do if opener.valid then opener.destroy() end end
  storage.openers = {}
end

remote.add_interface("shm-gui-engine-examples", {
  reset = function(player_index, enabled)
    dispose()
    initialize()
    local player = assert(game.get_player(player_index))
    local root = engine:mount(player.gui.screen, "ExamplesRoot", {key = "examples", props = {
      p1 = engine.store:ref({"p1"}), p2 = engine.store:ref({"p2"}), p3 = engine.store:ref({"p3"}), enabled = enabled,
    }})
    storage.roots[player_index] = root
    local opener = player.gui.screen.add{type = "button", name = "shm_gui_examples_open", caption = "ENGINE-OPEN"}
    opener.location = {8, 400}
    opener.style.width = 250
    storage.openers[player_index] = opener
    storage.api_roots[player_index] = engine:mount(player.gui.screen, "NativeRegressions", {
      key = "native-regressions", props = {owner = player},
    })
  end,
  dispose = dispose,
  native = function(player_index)
    local id = assert(storage.api_roots[player_index])
    local items = children(id)
    return {
      root = engine:element(id), root_renders = storage.gui_engine.instances[id].renders,
      widgets = engine:element(items.widgets.id), first = engine:element(items.first.id),
      first_state = engine:context(items.first.id):get("vertical"), owner = engine:context(id).props.owner,
    }
  end,
  set_native_state = function(player_index, key, name, value)
    local items = children(assert(storage.api_roots[player_index]))
    engine:context(assert(items[key]).id):set(name, value)
  end,
  close_native = function(player_index) engine:close(assert(storage.api_roots[player_index])) end,
  open_native = function(player_index) engine:open(assert(storage.api_roots[player_index])) end,
  refresh = function() engine:refresh() end,
  -- Recovery test: arm the root's broken render and deliver it through the
  -- ordinary dispatch; the caller sees the error the mod's handler would log.
  break_root = function(player_index)
    local ok, err = pcall(function() engine:dispatch("engine_explode", {}) end)
    return {ok = ok, err = tostring(err)}
  end,
  heal_root = function(player_index)
    local root = assert(storage.roots[player_index])
    local ok, err = pcall(function() engine:context(root):set("broken", false) end)
    return ok, tostring(err)
  end,
  snapshot = function(player_index)
    local root_id = assert(storage.roots[player_index])
    local root = storage.gui_engine.instances[root_id]
    local items = children(root_id)
    local label = engine:element(items.left.id).children[1]
    local result = {
      open = root.open, root_renders = root.renders, root_index = engine:element(root_id).index,
      left_count = items.left.state.count, right_count = items.right.state.count,
      left_renders = items.left.renders, c2_renders = items.c2.renders, c3_renders = items.c3.renders,
      c3_index = engine:element(items.c3.id).index, c2_caption = engine:element(items.c2.id).caption,
      caption = label.caption, label_width = label.style.minimal_width, label_max_width = label.style.maximal_width,
      label_font = label.style.font, label_style = label.style.name,
      p1 = storage.model.p1, p2 = storage.model.p2,
      observer_created = storage.model.observer_created, observer_destroyed = storage.model.observer_destroyed,
      observer_events = storage.model.observer_events, observer_exists = items.observer ~= nil,
    }
    if items.observer then
      result.observer_ticks = items.observer.state.ticks
      result.observer_renders = items.observer.renders
      result.observer_caption = engine:element(items.observer.id).caption
    end
    return result
  end,
})
