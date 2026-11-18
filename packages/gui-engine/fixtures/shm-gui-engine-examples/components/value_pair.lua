local pair = {}

function pair.register(gui)
  gui.define("ValuePair", {
    props = {first = 0, second = 0, prefix = ""},
    render = function(ctx)
      return {type = "label", caption = ctx.props.prefix .. tostring(ctx.props.first + ctx.props.second)}
    end,
  })
end

return pair
