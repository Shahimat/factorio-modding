local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local model = require('src.gui.model')
local views = require('src.gui.modal.shared.detail_views')
local AssignmentList = require('src.gui.modal.feat.assignment_list_gui')
local AssignmentEditor = require('src.gui.modal.feat.assignment_editor_gui')

local function warning_name(used, name)
  local result, index = name, 1
  while used[result] do
    index = index + 1
    result = name .. '_' .. index
  end
  used[result] = true
  return result
end

local PlatformDetail = {
  name = 'PlatformDetail',
  version = 3,
  state = { selection = {} },
  props = { platform_index = 0, force_name = '', rows = {}, warnings = {}, width = 0 },
  actions = {
    select = function(ctx, event)
      ctx:set('selection', event.payload)
    end,
  },
  render = function(ctx)
    local props = ctx.props
    local columns = layout.detail_columns(props.width)
    local selection = ctx:get('selection') or {}
    local rows = props.rows or {}
    local selected = rows[1] and rows[1].index
    if selection.id then
      for _, row in ipairs(rows) do
        if row.index == selection.id then
          selected = row.index
          break
        end
      end
    end

    local children, names = {}, {}
    for _, warning in ipairs(props.warnings or {}) do
      local name = warning_name(names, warning.name)
      children[#children + 1] = views.warning('warning-' .. name, name, warning.caption, props.width)
    end
    children[#children + 1] = {
      type = 'flow', key = 'columns', name = 'shm_ol_row_columns_' .. props.platform_index,
      direction = columns.below and 'vertical' or 'horizontal', raise_hover_events = true,
      style_mods = columns.below
        and { vertical_spacing = layout.SECTION_GAP }
        or { horizontal_spacing = layout.SECTION_GAP, vertical_align = 'top' },
      children = {
        {
          component = AssignmentList.name, key = 'list',
          props = {
            platform_index = props.platform_index, rows = rows, width = columns.list,
            selected = selected,
            mode = selected == selection.id and selection.mode or nil,
          },
          on = { selected = 'select' },
        },
        {
          type = 'frame', key = 'pane', name = 'shm_ol_row_detail', style = 'inside_deep_frame', direction = 'vertical',
          style_mods = { width = columns.pane, padding = layout.CARD_PADDING },
          children = {
            {
              component = AssignmentEditor.name, key = selected or 'empty',
              props = {
                platform_index = props.platform_index, width = columns.pane - 2 * layout.CARD_PADDING,
                row = selected and model.detail_ref(props.force_name, props.platform_index, 'assignments', selected),
              },
            },
          },
        },
      },
    }
    return {
      type = 'flow', name = 'shm_ol_row_detail_root', direction = 'vertical', raise_hover_events = true,
      style_mods = { vertical_spacing = layout.SECTION_GAP },
      children = children,
    }
  end,
}

gui.define(PlatformDetail.name, PlatformDetail)
return PlatformDetail
