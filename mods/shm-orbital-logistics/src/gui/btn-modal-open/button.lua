local mod_gui = require('mod-gui')

local button = {}

button.NAME = 'shm_ol_overview_button'
local L = 'shm-orbital-logistics.'

local styled = {}

function button.ensure(player)
  local legacy = player.gui.top[button.NAME]
  if legacy and legacy.get_mod() == script.mod_name then
    legacy.destroy()
  end
  local flow = mod_gui.get_button_flow(player)
  local open = flow[button.NAME]
  if open == nil then
    open = flow.add({
      type = 'sprite-button',
      name = button.NAME,
      sprite = 'shm-ol-gui-button',
    })
    styled[player.index] = nil
  end
  if not styled[player.index] then
    open.style = 'shm_ol_mod_button'
    open.style.size = 37
    open.style.padding = -2
    open.sprite = 'shm-ol-gui-button'
    open.tooltip = { L .. 'overview-open' }
    styled[player.index] = true
  end
  return open
end

function button.ensure_all()
  for _, player in pairs(game.players) do
    button.ensure(player)
  end
end

function button.on_player_created(event)
  local player = game.get_player(event.player_index)
  if player then
    button.ensure(player)
  end
end

return button
