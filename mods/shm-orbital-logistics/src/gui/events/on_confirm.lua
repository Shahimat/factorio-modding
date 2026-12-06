local engine_api = require('src.gui.engine')
local guard = require('src.gui.events.guard')

local function handle(event)
  engine_api.confirm_amount(event.player_index)
end

return { handle = guard.wrap('on_confirm', handle) }
