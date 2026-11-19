-- Clean display-only container: wraps body fragments into a directed flow.
-- Interactive elements cannot live inside — their actions would resolve
-- against Box; interactive children are components of their own and live in
-- the owning component's own tree.
local gui = require('gui-engine.init')

local Box = {
  name = 'Box',
  props = {
    direction = 'vertical',
    name = '',
    style_mods = {},
    children = {},
  },
  render = function(ctx)
    local body = ctx.props.children
    local children = {}
    for index = 1, #body do
      children[index] = body[index]
    end
    return {
      type = 'flow',
      name = ctx.props.name ~= '' and ctx.props.name or nil,
      direction = ctx.props.direction,
      style_mods = ctx.props.style_mods,
      children = children,
    }
  end,
}

gui.define(Box.name, Box)
return Box
