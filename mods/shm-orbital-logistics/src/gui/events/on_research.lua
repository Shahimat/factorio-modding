local model = require('src.gui.model')
local items_available = require('prototypes.items_available')
local filters = require('prototypes.filters')
local guard = require('src.gui.events.guard')

local function handle(event)
  local force = event.force or (event.research and event.research.force) or event.destination
  if event.source_name then
    filters.on_forces_merged(event.destination)
    items_available.invalidate(event.source_name)
  end
  if force and force.valid then
    items_available.invalidate(force.name)
    model.refresh_watched(force.name)
  else
    items_available.invalidate()
  end
end

return { handle = guard.wrap('on_research', handle) }
