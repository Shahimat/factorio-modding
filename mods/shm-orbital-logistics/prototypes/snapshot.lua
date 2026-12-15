local pods = require('prototypes.pods')

local snapshot = {}

function snapshot.of_hub(hub, planet_supplies)
  local platform = hub.surface.platform
  local contents, incoming = pods.read(hub, planet_supplies)
  return {
    platform = platform,
    hub = hub,
    location = platform and platform.space_location and platform.space_location.name or nil,
    contents = contents,
    incoming = incoming,
  }
end

return snapshot
