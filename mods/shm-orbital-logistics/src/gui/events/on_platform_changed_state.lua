local controller = require('prototypes.controller')
local model = require('src.gui.model')
local guard = require('src.gui.events.guard')

local function handle(event)
  controller.on_platform_changed(event)
  model.on_platform_changed_state(event)
end

return { handle = guard.wrap('on_space_platform_changed_state', handle, 'OL-MODEL-ERROR') }
