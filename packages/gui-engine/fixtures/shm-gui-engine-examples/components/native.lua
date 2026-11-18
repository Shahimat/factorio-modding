local VALUE = require("gui-engine.value")

local regressions = {}

function regressions.register(gui)
  gui.define("NativeWidgets", {
    state = {amount = 6, maximum = 10, icon = true, item = "iron-plate"},
    render = function(ctx)
      return {type = "flow", direction = "vertical", children = {
        {type = "slider", name = "shm_reg_slider", minimum_value = 0, maximum_value = ctx:get("maximum"),
          value_step = 2, discrete_values = true, value = ctx:get("amount"), style_mods = {width = 240}},
        {type = "textfield", name = "shm_reg_text", icon_selector = ctx:get("icon"), text = "API"},
        {type = "choose-elem-button", name = "shm_reg_choose", elem_type = "item", item = ctx:get("item")},
      }}
    end,
  })
  gui.define("RecreatedRoot", {
    state = {vertical = true},
    render = function(ctx)
      return {type = "flow", direction = ctx:get("vertical") and "vertical" or "horizontal",
        children = {{type = "label", caption = "First child"}}}
    end,
  })
  gui.define("NativeRegressions", {
    props = {items = {{amount = 2}, {amount = 3}}},
    render = function(ctx)
      local total = 0
      for _, item in ipairs(ctx.props.items) do total = total + item.amount end
      assert(VALUE.is_object(ctx.props.owner), "Native player prop must remain a LuaObject")
      return {
        type = "frame", name = "shm_gui_regressions", caption = "API regressions",
        direction = "vertical", location = {300, 4}, style_mods = {width = 280, padding = 4},
        children = {
          {type = "label", name = "shm_reg_array", caption = "Items: " .. total},
          {component = "NativeWidgets", key = "widgets"},
          {component = "RecreatedRoot", key = "first"},
          {type = "label", name = "shm_reg_after", caption = "Stable sibling"},
          {type = "flow", name = "shm_reg_leaves", direction = "horizontal", children = {
            {type = "button", name = "shm_reg_leaf", caption = "Recovered leaf"},
            {type = "label", name = "shm_reg_peer", caption = "Peer"},
          }},
        },
      }
    end,
  })
end

return regressions
