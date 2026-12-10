local gui = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local legacy_cleanup = require('src.gui.legacy_cleanup')
local apply = require('src.gui.modal.shared.apply')
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local guard = require('src.gui.events.guard')

local legacy_cleaned = false

local function inputs(event)
  apply.on_tick(event)
  drag.on_tick(event)
  pipette.on_tick(event)
end

local function run(event)
  if not legacy_cleaned then
    legacy_cleaned = true
    legacy_cleanup.remove_all()
  end
  gui.on_tick(event)
  open_button.on_tick(event)
  inputs(event)
  return 0
end

return {
  run = guard.wrap('on_tick', run, 'OL-TICK-ERROR'),
  sim_inputs = guard.wrap('on_sim_tick_apply', inputs, 'OL-TICK-ERROR'),
}
