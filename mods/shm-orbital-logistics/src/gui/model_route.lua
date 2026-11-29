-- Clean route building for the modal: the full schedule loop model from a
-- live platform. Game-coupled on purpose; stays out of components.

local route_logic = require('src.gui.overview_route')

local model_route = {}

local function place_label(name)
  local prototype = prototypes.space_location[name]
  return prototype and prototype.localised_name or name
end

--- PlatformSchedule is a {current, records} snapshot, not a record array.
--- Departure history per platform lives in `history[index]` (the observed
--- origin of the current leg), mirroring the old route tags.
function model_route.build(platform, history, index)
  local stops = {}
  local schedule = platform.schedule
  for record_index, record in ipairs(schedule and schedule.records or {}) do
    stops[record_index] = record.station or '?'
  end
  local location = platform.space_location
  local connection = platform.space_connection
  local last = platform.last_visited_space_location
  local from, to
  if connection and last then
    -- Connection prototype ends are fixed and do not swap on the return leg.
    if last.name == connection.from.name then
      from, to = last.name, connection.to.name
    elseif last.name == connection.to.name then
      from, to = last.name, connection.from.name
    end
  end
  local records_signature = helpers.table_to_json(stops)
  local remembered = history[index]
  local departure = remembered and remembered.records_signature == records_signature and remembered.departure or nil
  local built = route_logic.build(stops, schedule and schedule.current, location and location.name, from, to, departure)
  if location then
    departure = built.active_stop
  end
  history[index] = { records_signature = records_signature, departure = departure }
  local resolved = {}
  for stop_index, name in ipairs(built.stops) do
    local prototype = prototypes.space_location[name]
    resolved[stop_index] = {
      name = name,
      sprite = prototype and ('space-location/' .. name) or 'utility/questionmark',
      label = prototype and prototype.localised_name or name,
    }
  end
  return {
    stops = resolved,
    loop = built.loop,
    active_stop = built.active_stop,
    active_leg = built.active_leg,
    -- The observed flight leg in words, for the row status.
    leg = from and to and { from = place_label(from), to = place_label(to) } or nil,
  }
end

return model_route
