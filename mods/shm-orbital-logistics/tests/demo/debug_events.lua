-- Declarative registrations for the extended demo network observers.
-- Called only from the debug wiring in control.lua.
local network = require('tests.demo.network')

local function register_debug_events()
  script.on_event(defines.events.on_rocket_launch_ordered, network.on_launch)
  script.on_event({ defines.events.on_cargo_pod_started_ascending, defines.events.on_cargo_pod_finished_ascending }, network.on_departure)
  script.on_event(defines.events.on_cargo_pod_delivered_cargo, network.on_delivery)
  script.on_event(defines.events.on_forces_merging, network.on_forces_merging)
end

return { register_debug_events = register_debug_events }
