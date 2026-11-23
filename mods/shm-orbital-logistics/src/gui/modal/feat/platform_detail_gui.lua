-- Feature component: the detail area of one expanded platform row. Red
-- warnings, section rows (purpose, places, direction/proxy, per-group item
-- details) and the "Giving in this orbit" block. Actions apply domain
-- changes immediately, exactly like the legacy gui did; the per-second
-- model refresh brings the new state into props.
--
-- Style classes matter: a vertical flow's style accepts vertical_spacing,
-- a horizontal flow's (and tables') accept horizontal_spacing — the wrong
-- one throws mid-render.

local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local Label = require('src.gui.modal.components.label_gui')
local Box = require('src.gui.modal.components.box_gui')
local PlacesPicker = require('src.gui.modal.widget.places_picker_gui')
local detail_model = require('src.gui.modal.shared.detail_model')
local apply = require('src.gui.modal.shared.apply')

local PlatformDetail = {
  name = 'PlatformDetail',
  state = {
    open = {},    -- section index -> details expanded
    purpose = {}, -- section index -> chosen purpose dropdown index
    places = {},  -- section index -> chosen place names from the picker
  },
  props = {
    platform = {},
    width = 0,
  },
  actions = {
    toggle_details = function(ctx, event)
      local index = event.element.tags.section
      local open = ctx:get('open')
      if open[index] then
        open[index] = nil
      else
        open[index] = true
      end
      ctx:set('open', open)
    end,
    purpose_changed = function(ctx, event)
      local index = event.element.tags.section
      local purpose = ctx:get('purpose')
      purpose[index] = event.element.selected_index
      ctx:set('purpose', purpose)
      local kind = detail_model.PURPOSES[event.element.selected_index] or 'none'
      local places = ctx:get('places')[index]
      if places == nil then
        for _, row in ipairs(ctx.props.platform.detail.sections) do
          if row.index == index then
            places = row.places or {}
          end
        end
      end
      apply.purpose(game.get_player(ctx.player_index), ctx.props.platform.index, index, kind, places)
    end,
    places_changed = function(ctx, event)
      -- The picker child key carries the section index: "places<index>:<tag>".
      local index = tonumber(string.match(event.source, '^places(%d+)'))
      if index == nil then
        return
      end
      local places = ctx:get('places')
      places[index] = event.payload.selected
      ctx:set('places', places)
      local purpose = ctx:get('purpose')[index]
      if purpose == nil then
        for _, row in ipairs(ctx.props.platform.detail.sections) do
          if row.index == index then
            purpose = row.purpose_index
          end
        end
      end
      apply.purpose(game.get_player(ctx.player_index), ctx.props.platform.index, index,
        detail_model.PURPOSES[purpose] or 'none', event.payload.selected)
    end,
    depot = function(ctx, event)
      local tags = event.element.tags
      apply.depot_setting(game.get_player(ctx.player_index), ctx.props.platform.index, tags.section, tags.setting)
    end,
  },
  render = function(ctx)
    local platform = ctx.props.platform
    local detail = platform.detail
    local width = ctx.props.width
    local open = ctx:get('open')
    local purpose_state = ctx:get('purpose')
    local plat = platform.index
    local children = {}

    -- Red warnings: disabled providing and depot source traps.
    for _, warning in ipairs(detail.warnings) do
      children[#children + 1] = {
        component = Label.name, key = warning.name,
        props = {
          caption = warning.caption, name = warning.name,
          style_mods = { font_color = { 1, 0.3, 0.3 }, single_line = false, maximal_width = width },
        },
      }
    end

    -- Sections block.
    children[#children + 1] = {
      component = Label.name, key = 'sections-title',
      props = { caption = { constants.PREFIX .. '.sections' }, style = 'caption_label' },
    }
    local row_layout = layout.section_row(width)
    for _, row in ipairs(detail.sections) do
      local locked = row.locked_caption
      local index = row.index
      local section_children = {
        {
          type = 'sprite-button', name = 'shm_ol_expand',
          sprite = open[index] and 'utility/collapse' or 'utility/expand',
          tooltip = { constants.PREFIX .. '.' .. (open[index] and 'collapse' or 'expand') },
          tags = { card = plat, section = index }, on_click = 'toggle_details',
          style_mods = { size = layout.TOGGLE },
        },
        {
          type = 'label', caption = row.caption,
          style_mods = { width = row_layout.name, single_line = false },
          tooltip = row.released_mark and { constants.PREFIX .. '.section-released' } or row.caption,
        },
        {
          type = 'drop-down', name = 'shm_ol_purpose_' .. plat .. '_' .. index,
          items = {
            { constants.PREFIX .. '.purpose-none' }, { constants.PREFIX .. '.purpose-reserve' },
            { constants.PREFIX .. '.purpose-cargo' }, { constants.PREFIX .. '.purpose-depot' },
          },
          selected_index = purpose_state[index] or row.purpose_index,
          tags = { card = plat, section = index },
          enabled = locked == nil,
          tooltip = locked,
          on_selection_state_changed = 'purpose_changed',
          style_mods = { width = layout.PURPOSE },
        },
      }
      if row.released_mark then
        section_children[2].caption = { '', row.caption, ' ', { constants.PREFIX .. '.section-released-mark' } }
        section_children[2].style_mods.font_color = { 1, 0.75, 0.3 }
      end
      if row.places ~= nil then
        section_children[#section_children + 1] = {
          component = PlacesPicker.name,
          -- The tag text in the key resets the picker when the applied tag
          -- changes elsewhere (rename, direction click).
          key = 'places' .. index .. ':' .. row.tag_text,
          props = {
            name = 'shm_ol_places_' .. plat .. '_' .. index,
            selected = row.places,
            enabled = locked == nil,
            tooltip = locked or { constants.PREFIX .. '.places-tooltip' },
            columns = row_layout.places,
          },
          on = { changed = 'places_changed' },
        }
      end
      local section_bar = {
        type = 'flow', name = 'shm_ol_section_bar_' .. plat .. '_' .. index, direction = 'horizontal',
        style_mods = { horizontal_spacing = layout.GAP, vertical_align = 'top' },
        children = section_children,
      }
      local entry_children = { section_bar }
      if row.depot then
        -- One setting for the whole block and every hub of the group; legacy
        -- stays legacy until an explicit click on one of these buttons.
        local up = row.depot.up
        local proxy = row.depot.proxy
        local direction_sprite = '[img=utility/side_menu_space_platforms_icon]['
          .. (up and '[img=utility/left_arrow]' or '[img=utility/right_arrow]') .. '[img=shm-ol-depot-planet]'
        local direction_caption = helpers.is_valid_sprite_path('utility/side_menu_space_platforms_icon')
          and helpers.is_valid_sprite_path('shm-ol-depot-planet') and direction_sprite
          or { constants.PREFIX .. '.depot-' .. (up and 'up' or 'down') }
        local legacy = row.depot.legacy and { constants.PREFIX .. '.depot-legacy-tooltip' } or nil
        entry_children[#entry_children + 1] = {
          type = 'flow', direction = 'horizontal', style_mods = { horizontal_spacing = layout.GAP },
          children = {
            {
              type = 'button', name = 'shm_ol_depot_direction_' .. plat .. '_' .. index,
              caption = direction_caption,
              tooltip = locked or legacy
                or { constants.PREFIX .. '.depot-direction-tooltip', { constants.PREFIX .. '.depot-' .. (up and 'up' or 'down') } },
              enabled = locked == nil, tags = { card = plat, section = index, setting = 'direction' },
              on_click = 'depot', style_mods = { width = layout.PURPOSE, height = layout.ITEM, padding = 0 },
            },
            {
              type = 'button', name = 'shm_ol_depot_proxy_' .. plat .. '_' .. index,
              caption = { '', proxy and '✓ ' or '✗ ', { constants.PREFIX .. (proxy and '.depot-proxy-on' or '.depot-proxy-off') } },
              tooltip = locked or { '', { constants.PREFIX .. '.depot-proxy-tooltip' },
                legacy and '\n\n' or '', legacy or '' },
              enabled = locked == nil, tags = { card = plat, section = index, setting = 'proxy' },
              on_click = 'depot', style_mods = { width = layout.PURPOSE, height = layout.ITEM },
            },
          },
        }
      end
      -- Per-group details: a short collapsed status or full item rows.
      local detail_children = {}
      local entry = row.entry
      if open[index] then
        for _, item in ipairs(entry.items or {}) do
          local text_width = width - layout.ITEM - layout.GAP
          detail_children[#detail_children + 1] = {
            type = 'flow', direction = 'horizontal', style_mods = { horizontal_spacing = layout.GAP },
            children = {
              {
                type = 'sprite-button', sprite = 'item/' .. item.name, style = 'slot_button',
                number = item.count,
                tooltip = '[item=' .. item.name .. (item.quality and (',quality=' .. item.quality) or '') .. ']',
                style_mods = { size = layout.ITEM },
              },
              {
                type = 'flow', direction = 'vertical', style_mods = { width = text_width },
                children = {
                  {
                    component = Label.name, key = 'phrase',
                    props = {
                      caption = { '', item.icon, item.phrase },
                      style_mods = { single_line = false, maximal_width = text_width },
                    },
                  },
                  {
                    component = Label.name, key = 'numbers',
                    props = {
                      caption = { '', item.status and { '', item.status, ' · ' } or '', item.amounts },
                      style_mods = { single_line = false, maximal_width = text_width, font_color = { 0.7, 0.7, 0.7 } },
                    },
                  },
                },
              },
            },
          }
        end
      else
        local collapsed = entry.collapsed or { icon = '', caption = { constants.PREFIX .. '.details-none' } }
        detail_children[1] = {
          component = Label.name, key = 'collapsed',
          props = {
            caption = { '', collapsed.icon, collapsed.caption },
            style_mods = { single_line = false, maximal_width = width },
          },
        }
      end
      entry_children[#entry_children + 1] = {
        type = 'flow', name = 'shm_ol_details_' .. plat .. '_' .. index, direction = 'vertical',
        style_mods = { width = width },
        children = detail_children,
      }
      -- The section wrapper holds interactive controls, so it stays a plain
      -- flow in this component's own tree: a Box body cannot carry actions.
      children[#children + 1] = {
        type = 'flow', name = 'shm_ol_section_' .. plat .. '_' .. index, direction = 'vertical',
        style_mods = { vertical_spacing = layout.GAP },
        children = entry_children,
      }
    end

    -- "Giving in this orbit": rows per tagged group, then exceptions.
    children[#children + 1] = {
      component = Label.name, key = 'now-title',
      props = { caption = { constants.PREFIX .. '.now' }, style = 'caption_label' },
    }
    if #detail.now_rows == 0 then
      children[#children + 1] = {
        component = Label.name, key = 'now-empty',
        props = {
          caption = { constants.PREFIX .. '.now-nothing' },
          style_mods = { single_line = false, maximal_width = width },
        },
      }
    else
      local name_width = math.floor((width - layout.ITEM - 2 * layout.GAP) / 2)
      local status_width = width - layout.ITEM - 2 * layout.GAP - name_width
      local now_children = {}
      for _, row in ipairs(detail.now_rows) do
        now_children[#now_children + 1] = {
          type = 'sprite-button', sprite = row.anchor and ('item/' .. row.anchor.name) or 'utility/questionmark',
          style = 'slot_button', tooltip = row.group, style_mods = { size = layout.ITEM },
        }
        now_children[#now_children + 1] = {
          type = 'label', caption = row.group, tooltip = row.group,
          style_mods = { width = name_width, font = 'default-semibold' },
        }
        now_children[#now_children + 1] = {
          type = 'label', caption = { '', row.icon, row.caption },
          style_mods = { single_line = false, width = status_width },
        }
      end
      children[#children + 1] = {
        type = 'table', name = 'shm_ol_now', column_count = 3,
        style_mods = { cell_padding = 0, horizontal_spacing = layout.GAP },
        children = now_children,
      }
    end
    if #detail.now_exceptions > 0 then
      children[#children + 1] = {
        component = Label.name, key = 'exceptions-title',
        props = { caption = { constants.PREFIX .. '.now-exceptions' }, style = 'caption_label' },
      }
      local exception_children = {}
      for _, bucket in ipairs(detail.now_exceptions) do
        local shown = math.min(10, #bucket.items)
        local more = #bucket.items - shown
        local icons = {}
        for i = 1, shown do
          local item = bucket.items[i]
          icons[#icons + 1] = {
            type = 'sprite-button', sprite = 'item/' .. item.name, style = 'slot_button',
            number = item.count,
            tooltip = '[item=' .. item.name .. (item.quality and (',quality=' .. item.quality) or '') .. ']',
            style_mods = { size = layout.ITEM },
          }
        end
        local first = {
          component = Box.name, key = 'icons', props = { direction = 'vertical', children = icons },
        }
        if more > 0 then
          first.props.children[#first.props.children + 1] = {
            type = 'label', name = 'shm_ol_exception_more', caption = { constants.PREFIX .. '.now-more', more },
            tooltip = bucket.tooltip,
            style_mods = { single_line = false, font_color = { 0.7, 0.7, 0.7 } },
          }
        end
        exception_children[#exception_children + 1] = first
        exception_children[#exception_children + 1] = {
          component = Label.name, key = 'status',
          props = {
            caption = { '', bucket.icon, bucket.text },
            tooltip = bucket.tooltip,
            style_mods = { single_line = false },
          },
        }
      end
      children[#children + 1] = {
        type = 'table', column_count = 2,
        style_mods = { cell_padding = 0, horizontal_spacing = layout.GAP },
        children = exception_children,
      }
    end
    return {
      type = 'flow', name = 'shm_ol_row_detail', direction = 'vertical',
      style_mods = { vertical_spacing = layout.GAP },
      children = children,
    }
  end,
}

gui.define(PlatformDetail.name, PlatformDetail)
return PlatformDetail
