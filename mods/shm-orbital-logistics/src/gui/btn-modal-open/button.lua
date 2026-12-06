local REPAIR_TICKS = 60
local SIZE = 37
local PADDING = -2
local STYLE = 'shm_ol_mod_button'
local SPRITE = 'shm-ol-gui-button'

local mod_gui = require('mod-gui')
local constants = require('src.gui.modal.shared.constants')

local button = {}

button.NAME = 'shm_ol_overview_button'

local function styled(style)
  return style.name == STYLE
    and style.minimal_width == SIZE and style.maximal_width == SIZE
    and style.minimal_height == SIZE and style.maximal_height == SIZE
    and style.left_padding == PADDING and style.right_padding == PADDING
    and style.top_padding == PADDING and style.bottom_padding == PADDING
end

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
      sprite = SPRITE,
    })
  end
  if not styled(open.style) then
    open.style = STYLE
    open.style.size = SIZE
    open.style.padding = PADDING
  end
  if open.sprite ~= SPRITE then
    open.sprite = SPRITE
  end
  local tooltip = open.tooltip
  if type(tooltip) ~= 'table' or tooltip[1] ~= constants.PREFIX .. '.overview-open' then
    open.tooltip = { constants.PREFIX .. '.overview-open' }
  end
  return open
end

function button.ensure_all()
  for _, player in pairs(game.players) do
    button.ensure(player)
  end
end

function button.on_tick()
  if game.tick % REPAIR_TICKS == 0 then
    button.ensure_all()
  end
end

function button.on_player_created(event)
  local player = game.get_player(event.player_index)
  if player then
    button.ensure(player)
  end
end

return button
