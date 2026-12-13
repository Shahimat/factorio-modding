local filters = require('prototypes.filters')
local model = require('src.gui.model')
local guard = require('src.gui.events.guard')

local function handle(event)
  local section = event.section
  local owner = section and section.valid and section.owner
  local force = owner and owner.valid and owner.force
  local name = force and force.name
  local marked = filters.on_slot_changed(event)
  if name and (marked or filters.on_group_changed(event)) then
    model.refresh_watched(name)
  end
end

return { handle = guard.wrap('on_slot_changed', handle) }
