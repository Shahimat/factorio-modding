-- A logistic slot changed on any entity. An assignment linked to the
-- changed vanilla group is rebuilt in the same tick; the gui model follows
-- through apply.
local filters = require('prototypes.filters')
local apply = require('src.gui.modal.shared.apply')

local function guarded(handle)
  return function(event)
    local ok, err = pcall(handle, event)
    if not ok then
      log('OL-GUI-ERROR on_slot_changed: ' .. tostring(err))
    end
  end
end

local function handle(event)
  if filters.on_group_changed(event) then
    local owner = event.section and event.section.owner
    if owner and owner.valid and owner.force then
      apply.refresh_force(owner.force.name)
    end
  end
end

return { handle = guarded(handle) }
