-- Feature component and root: the amount window of one board slot — a small
-- window next to the clicked slot with the item, a slider of whole stacks
-- (ten notches: 0 to 9 stacks of the item), the value field and the confirm
-- button, like the count bar of the game's own item chooser. A fresh root is
-- mounted per opening (shared/apply passes the slot in props); confirm — the
-- button, Enter in the field or the Enter key while the window is open
-- (engine.confirm_amount) — writes the minimum through shared/apply and the
-- window goes away. The typed text is kept as typed: only the slider
-- rewrites the field.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local counts = require('src.gui.modal.shared.counts')
local apply = require('src.gui.modal.shared.apply')

local NOTCHES = 10

local Amount = {
  name = 'Amount',
  state = { value = 0, text = '0' },
  props = {
    player = 0, platform = 0, filter = 0, block = 0, pos = 0,
    item = '', value = 0, stack = 100, anchor = nil,
  },
  on_create = function(ctx)
    ctx:set('value', ctx.props.value)
    ctx:set('text', tostring(ctx.props.value))
  end,
  actions = {
    slide = function(ctx, event)
      -- The slider counts stacks; the value is the stack size times them.
      local value = math.max(0, math.floor(event.element.slider_value + 0.5)) * ctx.props.stack
      ctx:set('value', value)
      ctx:set('text', tostring(value))
    end,
    typed = function(ctx, event)
      local raw = event.element.text
      local value = tonumber(raw)
      -- An incomplete number keeps the last valid value.
      if value then
        ctx:set('value', math.max(0, math.floor(value)))
      end
      ctx:set('text', raw)
    end,
    confirm = function(ctx)
      apply.board_min(ctx.props.player, ctx.props.platform, ctx.props.filter, ctx.props.block, ctx.props.pos, ctx:get('value'))
      apply.close_amount(ctx.props.player)
    end,
  },
  render = function(ctx)
    local value = ctx:get('value')
    return {
      type = 'frame', name = 'shm_ol_amount', style = 'inside_shallow_frame_with_padding', direction = 'vertical',
      style_mods = { width = layout.AMOUNT_WIDTH },
      children = {
        {
          type = 'flow', name = 'shm_ol_amount_row', direction = 'horizontal',
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'sprite-button', name = 'shm_ol_amount_item', sprite = 'item/' .. ctx.props.item,
              tooltip = '[item=' .. ctx.props.item .. ']', style = 'slot_button',
              style_mods = { size = layout.ITEM }, raise_hover_events = true,
            },
            {
              type = 'slider', name = 'shm_ol_amount_slider',
              minimum_value = 0, maximum_value = NOTCHES - 1, value_step = 1, discrete_values = true,
              value = counts.stacks(value, ctx.props.stack, NOTCHES), on_value_changed = 'slide',
              tooltip = { constants.PREFIX .. '.amount-slider-tooltip' },
              style_mods = { width = layout.AMOUNT_SLIDER }, raise_hover_events = true,
            },
            {
              type = 'textfield', name = 'shm_ol_amount_value', text = ctx:get('text'),
              numeric = true, allow_decimal = false, allow_negative = false,
              style = 'slider_value_textfield', on_text_changed = 'typed', on_confirmed = 'confirm',
              style_mods = { width = layout.AMOUNT_FIELD, height = layout.ITEM },
            },
            {
              type = 'sprite-button', name = 'shm_ol_amount_confirm', sprite = 'utility/check_mark_white',
              style = 'item_and_count_select_confirm', tooltip = { constants.PREFIX .. '.amount-confirm' },
              on_click = 'confirm',
            },
          },
        },
      },
    }
  end,
}

gui.define(Amount.name, Amount)
return Amount
