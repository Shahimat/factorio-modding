-- Registers the in-game FactorioTest suite (documented pattern, convention
-- testing). Scenarios await transfers ~950 ticks, sometimes more than once:
-- the default minute is not enough. The gui/lines suites were withdrawn
-- with the gui-engine migration and the supply lines freeze.
return function()
  require('__factorio-test__/init')({
    'tests.ingame.core',
    'tests.ingame.perf',
    'tests.ingame.groups',
    'tests.ingame.network',
  }, { default_timeout = 5 * 60 * 60 })
end
