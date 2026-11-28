-- A research finished or was reversed, a force was reset or merged: the
-- set of available items of the force changes. The choice filter cache is
-- dropped and the gui model is rebuilt, so open pickers take the new list.
local apply = require('src.gui.modal.shared.apply')
local items_available = require('prototypes.items_available')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_research: ' .. tostring(err))
    end
  end
end

local function handle(event)
  local force = event.force or (event.research and event.research.force) or event.dest
  if force and force.valid then
    items_available.invalidate(force.name)
    apply.refresh_force(force.name)
  else
    items_available.invalidate()
  end
end

return { handle = guarded(handle) }
