local OWNER, INTERFACE = "shm-orbital-logistics", "shm-orbital-perf-reads"
if not script or script.mod_name ~= OWNER then return end

local pods = require("__shm-orbital-logistics__/prototypes/pods")
local dispatcher = require("__shm-orbital-logistics__/prototypes/dispatcher")
local contents, incoming = pods.contents, pods.station_incoming
local stock_reads, incoming_reads
local orbit, population, previous_plans, previous_stock, previous_incoming, rotation

remote.add_interface(INTERFACE, {
  start = function(orbit_key, receiver_count)
    stock_reads, incoming_reads = 0, 0
    rotation = nil
    local orbits = orbit_key and storage.dispatch and storage.dispatch.orbits
    orbit = orbits and orbits[orbit_key]
    if orbit and orbit.cursor and orbit.donors and receiver_count > dispatcher.MAX_VISITS then
      population, previous_plans = receiver_count, orbit.donors
      previous_stock, previous_incoming = 0, 0
      local first = orbit.cursor % population
      rotation = {first = first, next = first, passes = 0, visits = 0, short = 0, short_at_cap = 0, plans = 0,
        incoming_mismatches = 0, stock_mismatches = 0}
    end
    pods.contents = function(hub)
      stock_reads = stock_reads + 1
      return contents(hub)
    end
    pods.station_incoming = function(hub)
      incoming_reads = incoming_reads + 1
      return incoming(hub)
    end
  end,
  sample_rotation = function()
    if not rotation then return end
    local next_position = orbit.cursor % population
    local visits = (next_position - rotation.next) % population
    local plans = orbit.donors - previous_plans
    rotation.passes = rotation.passes + 1
    rotation.visits = rotation.visits + visits
    rotation.plans = rotation.plans + plans
    if visits < dispatcher.MAX_VISITS then
      rotation.short = rotation.short + 1
      if plans == dispatcher.MAX_PODS then rotation.short_at_cap = rotation.short_at_cap + 1 end
    end
    if incoming_reads - previous_incoming ~= visits then rotation.incoming_mismatches = rotation.incoming_mismatches + 1 end
    if stock_reads - previous_stock ~= visits + plans then rotation.stock_mismatches = rotation.stock_mismatches + 1 end
    rotation.next, previous_plans = next_position, orbit.donors
    previous_stock, previous_incoming = stock_reads, incoming_reads
  end,
  stop = function()
    pods.contents, pods.station_incoming = contents, incoming
    local observed = rotation
    rotation, orbit = nil, nil
    return stock_reads, incoming_reads, observed
  end,
})
