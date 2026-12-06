local engine = require('src.gui.engine')
local guard = require('src.gui.events.guard')

return function(name)
  local function handle(event)
    engine.dispatch(name, event)
  end
  return { handle = guard.wrap(name, handle) }
end
