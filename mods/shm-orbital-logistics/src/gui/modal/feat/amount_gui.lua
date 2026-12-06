local NOTCHES = 10
local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local counts = require('src.gui.modal.shared.counts')
local apply = require('src.gui.modal.shared.apply')

local function change_pair(ctx, name, quality)
  local props = ctx.props
  local player = game.get_player(props.player)
  local changed = name and apply.board_swap(player, props.platform, props.assignment, props.block, props.pos,
    name, quality, props.item, props.quality, props.block_guard)
  if not changed then
    name, quality = props.item, props.quality
  end
  if not apply.open_amount(player, props.platform, props.assignment, props.block, props.pos,
    props.anchor, name, quality, props.block_guard) then
    apply.close_amount(props.player)
  end
end

local Amount = {
  name = 'Amount',
  state = { value = 0, text = '0' },
  props = {
    player = 0, platform = 0, assignment = 0, block = 0, pos = 0,
    item = '', quality = 'normal', value = 0, stack = 100, anchor = nil, block_guard = nil,
  },
  on_create = function(ctx)
    ctx:set('value', ctx.props.value)
    ctx:set('text', tostring(ctx.props.value))
  end,
  actions = {
    slide = function(ctx, event)
      local value = math.max(0, math.floor(event.element.slider_value + 0.5)) * ctx.props.stack
      ctx:set('value', value)
      ctx:set('text', tostring(value))
    end,
    typed = function(ctx, event)
      local raw = event.element.text
      local value = tonumber(raw)
      if value then
        ctx:set('value', math.max(0, math.floor(value)))
      end
      ctx:set('text', raw)
    end,
    swap = function(ctx, event)
      local value = event.element.elem_value
      change_pair(ctx, value and value.name, value and value.quality)
    end,
    quality = function(ctx, event)
      local chosen = event.element.elem_value
      change_pair(ctx, ctx.props.item, chosen or ctx.props.quality)
    end,
    confirm = apply.confirm_amount,
  },
  render = function(ctx)
    local value = ctx:get('value')
    local quality = ctx.props.quality or 'normal'
    return {
      type = 'frame', name = 'shm_ol_amount', style = 'inside_shallow_frame_with_padding', direction = 'vertical',
      style_mods = { width = layout.AMOUNT_WIDTH },
      children = {
        {
          type = 'flow', name = 'shm_ol_amount_row', direction = 'horizontal',
          style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'center' },
          children = {
            {
              type = 'choose-elem-button', name = 'shm_ol_amount_item', elem_type = 'item-with-quality',
              ['item-with-quality'] = { name = ctx.props.item, quality = quality },
              tooltip = { constants.PREFIX .. '.amount-item-tooltip' },
              style = 'slot_button', style_mods = { size = layout.ITEM },
              on_elem_changed = 'swap',
            },
            {
              type = 'choose-elem-button', name = 'shm_ol_amount_quality', elem_type = 'quality',
              elem_value = quality,
              tooltip = { constants.PREFIX .. '.amount-quality-tooltip' },
              style = 'slot_button', style_mods = { size = layout.ITEM },
              on_elem_changed = 'quality',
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
