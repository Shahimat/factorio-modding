local gui = require('src.gui.engine')
local open_button = require('src.gui.btn-modal-open.button')
local legacy_cleanup = require('src.gui.legacy_cleanup')
local controller = require('prototypes.controller')
local notices = require('prototypes.rejection_notices')
local model = require('src.gui.model')
local reorder = require('src.gui.modal.shared.reorder')
local apply = require('src.gui.modal.shared.apply')
local drag = require('src.gui.modal.shared.drag')
local pipette = require('src.gui.modal.shared.pipette')
local guard = require('src.gui.events.guard')

local handed_over = false
local roots_cleaned = false

local function inputs(event)
  notices.expire(game.tick, model.refresh_watched, reorder.expire_rejections)
  apply.on_tick(event)
  drag.on_tick(event)
  pipette.on_tick(event)
end

local function run(event)
  if not handed_over then
    handed_over = true
    controller.first_tick()
  end
  if not roots_cleaned then
    roots_cleaned = true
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
