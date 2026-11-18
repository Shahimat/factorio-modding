-- One native open click, then a stationary production header on both PNGs.
-- No FactorioTest, handler calls or synthetic replacement of the planet.
local shared = require("scenarios.orbital_spec")
local open = {}
for key, value in pairs(shared.actions[1]) do open[key] = value end
local negative
local destroyed_ring
local scenario = {
  name = "orbital-ring",
  capture = {before = 240, after = 420},
  result_at = 150,
  actions = {open},
  frame = shared.frame,
  reference_title = shared.reference_title
}

function scenario.setup(player, options)
  negative = options.negative
  shared.setup(player, options)
end

-- Externally damaged native content is repaired by the real mod's regular
-- refresh, without calling its handlers or renderer from the fixture.
scenario.actions[1].after = function(player)
  destroyed_ring = shared.destroy_ring(player)
end

function scenario.before(player)
  local checks = shared.ring_before(player, negative)
  checks[#checks + 1] = {name = "externally destroyed ring is restored without a package version bump",
    expected = true, actual = destroyed_ring ~= nil and not destroyed_ring.valid}
  return checks
end

function scenario.checks(player, observed)
  local checks = shared.ring_checks(player)
  checks[#checks + 1] = {
    name = "ring profile opens the production overview by native input",
    expected = true,
    actual = #observed == 1 and observed[1].name == "shm_ol_overview_button"
      and observed[1].owner == "shm-orbital-logistics"
  }
  return checks
end

return scenario
