local PANEL = 'shm_ol_panel'
local LINES = 'shm_ol_lines'

local legacy_cleanup = {}

local function remove(layer, name)
  local element = layer[name]
  if element ~= nil and element.get_mod() == script.mod_name then
    element.destroy()
  end
end

local function remove_roots(player)
  local gui = player.gui
  remove(gui.relative, PANEL)
  remove(gui.screen, PANEL)
  remove(gui.screen, LINES)
end

function legacy_cleanup.remove_all()
  for _, player in pairs(game.players) do
    remove_roots(player)
  end
end

return legacy_cleanup
