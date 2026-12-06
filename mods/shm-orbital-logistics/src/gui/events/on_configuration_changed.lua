local controller = require('prototypes.controller')
local gui = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local guard = require('src.gui.events.guard')

local function handle()
  controller.on_configuration_changed()
  gui.on_configuration_changed()
  open_button.ensure_all()
end

return { handle = guard.wrap('on_configuration_changed', handle) }
