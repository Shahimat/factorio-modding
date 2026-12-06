local gui = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local guard = require('src.gui.events.guard')

local function handle()
  gui.on_init()
  open_button.ensure_all()
  local driver = remote.interfaces['shm-ui-test-engine']
  if driver and driver.register_sim_tick then
    remote.call('shm-ui-test-engine', 'register_sim_tick', script.mod_name, 'on_sim_tick')
    remote.call('shm-ui-test-engine', 'register_sim_tick', script.mod_name, 'on_sim_tick_apply')
  end
end

return { handle = guard.wrap('on_init', handle) }
