local counter = {}

function counter.register(gui)
  gui.define("Counter", {
    props = {
      prefix = "", enabled = true, probe = false, button_caption = "+",
      zero_style = "label", active_style = "label",
    },
    state = {count = 0},
    render = function(ctx)
      local count = ctx:get("count")
      local button_mods = {width = 250, height = 32}
      if ctx.props.probe then
        button_mods.font_color = {0, 1, 1}
        button_mods.hovered_font_color = {0, 1, 1}
        button_mods.disabled_font_color = {0, 1, 1}
      end
      return {
        type = "flow", direction = "vertical",
        children = {
          {
            type = "label", key = "value", name = ctx.props.value_name, caption = ctx.props.prefix .. tostring(count),
            style = count == 0 and ctx.props.zero_style or ctx.props.active_style,
            style_mods = {width = 250, font = ctx.props.probe and "heading-1" or "default"},
          },
          {type = "button", key = "increment", caption = ctx.props.button_caption, enabled = ctx.props.enabled,
            style_mods = button_mods, on_click = "increment"},
        },
      }
    end,
    actions = {
      increment = function(ctx)
        ctx:set("count", ctx:get("count") + 1)
        ctx:emit("changed", {count = ctx:get("count")})
      end,
    },
  })
end

return counter
