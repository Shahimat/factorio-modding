local COMPONENT = require("gui-engine.component")
local BINDING = require("gui-engine.binding")
local STORE = require("gui-engine.store")
local RENDER = require("gui-engine.render")

local definitions = {}
local gui = {
  bind = BINDING.bind,
  prop = BINDING.prop,
  ref = STORE.ref,
  create_state = COMPONENT.state,
}

function gui.define(name, definition)
  COMPONENT.define(definitions, name, definition)
end

-- В on_load передаются уже существующие таблицы: new не пишет в них и не вызывает GUI/hooks.
function gui.new(state, model, adapter)
  return COMPONENT.new(state, model, adapter or RENDER, definitions)
end

return gui
