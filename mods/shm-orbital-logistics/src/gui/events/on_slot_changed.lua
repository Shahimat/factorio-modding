local filters = require('prototypes.filters')
local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  local section = event.section
  local owner = section and section.valid and section.owner
  local force = owner and owner.valid and owner.force
  local name = force and force.name
  local marked = filters.on_slot_changed(event)
  if name and (marked or filters.on_group_changed(event)) then
    engine_api.refresh_assignments(name)
  end
end

return { handle = guard.wrap('on_slot_changed', handle) }
