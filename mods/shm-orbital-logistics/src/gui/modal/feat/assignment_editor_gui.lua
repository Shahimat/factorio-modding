local gui = require('gui-engine.init')
local layout = require('src.gui.overview_layout')
local constants = require('src.gui.modal.shared.constants')
local apply = require('src.gui.modal.shared.apply')
local views = require('src.gui.modal.shared.detail_views')
local filters = require('prototypes.filters')
local item = require('prototypes.item')
local AssignmentSettings = require('src.gui.modal.feat.assignment_settings_gui')
local AssignmentGroup = require('src.gui.modal.feat.assignment_group_gui')

local function status(row, width, platform_index)
  local incoming_key = row.shared_incoming and '.state-hub-incoming' or '.state-incoming'
  local children = {
    views.heading('pane-state'),
    {
      type = 'label', key = 'line', name = 'shm_ol_assignment_status', raise_hover_events = true,
      caption = { '', row.status_icon, ' ', row.status_caption, ' · ', { constants.PREFIX .. incoming_key, row.incoming } },
      style_mods = { single_line = false, maximal_width = width },
    },
  }
  if row.broken then
    children[#children + 1] = views.warning('broken', 'shm_ol_assignment_warning', { constants.PREFIX .. '.warning-no-section' }, width)
  end
  for index, notice in ipairs(row.notices or {}) do
    local key = notice.kind .. '-' .. (notice.key or item.key(notice.item, notice.quality or item.NORMAL_QUALITY))
    local name = index == 1 and 'shm_ol_assignment_notice' or 'shm_ol_assignment_notice_' .. key
    local rich = notice.quality and notice.quality ~= item.NORMAL_QUALITY
      and ('[item=' .. notice.item .. ',quality=' .. notice.quality .. ']') or ('[item=' .. notice.item .. ']')
    local caption = { '', {
      constants.PREFIX .. (notice.kind == 'duplicate' and '.warning-duplicate' or '.warning-rejected'),
      rich, notice.other_caption,
    } }
    if notice.reason then
      local field = notice.reason == 'from' and row.kind == 'depot' and 'where' or notice.reason
      caption[#caption + 1] = ' · '
      caption[#caption + 1] = { constants.PREFIX .. '.warning-conflict-field', { constants.PREFIX .. '.pane-' .. field } }
    end
    if notice.other_platform_index then
      local platform_name = notice.other_platform_name
      caption[#caption + 1] = ' · '
      caption[#caption + 1] = { '', { 'entity-name.space-platform-hub' }, { 'colon' }, ' ',
        platform_name and platform_name ~= '' and platform_name or '#' .. notice.other_platform_index }
    end
    local warning = views.warning(key, name, caption, width)
    if notice.kind == 'rejected' then warning.tags = { card = platform_index, rejected_assignment = row.index } end
    children[#children + 1] = warning
  end
  return views.section('status', children)
end

local function groups(props, row)
  local children = {
    {
      type = 'flow', key = 'header', direction = 'horizontal', raise_hover_events = true,
      style_mods = { width = props.width, horizontal_spacing = layout.GAP, vertical_align = 'center' },
      children = { views.heading('pane-items') },
    },
  }
  local body_prefix = 'shm_ol_v2_block_body_' .. props.platform_index .. '_' .. row.index .. '_'
  for _, block in ipairs(row.blocks or {}) do
    local guard = block.guard
    if not guard or guard.group == nil or guard.token == nil then
      guard = filters.block_guard({
        group = guard and guard.group or block.group,
        token = guard and guard.token or block.token,
      }, block.index)
    end
    local body_name = body_prefix .. guard.token
    children[#children + 1] = {
      component = AssignmentGroup.name, key = body_name,
      props = {
        platform_index = props.platform_index, assignment_id = row.index, block = block, width = props.width,
        body_name = body_name, block_guard = guard,
        intake_open = row.intake_open, force_name = row.force_name,
      },
    }
  end
  children[#children + 1] = {
    type = 'button', key = 'add', name = 'shm_ol_v2_group_add_' .. props.platform_index .. '_' .. row.index,
    caption = { constants.PREFIX .. '.block-add-group' }, tags = { assignment = row.index },
    on_click = 'add_group', raise_hover_events = true, style = 'button', style_mods = { width = props.width, height = layout.SLOT },
  }
  return views.section('groups', children)
end

local AssignmentEditor = {
  name = 'AssignmentEditor',
  version = 4,
  props = { platform_index = 0, width = 0 },
  on_create = function(ctx)
    local row = ctx.props.row
    if row then ctx:emit('opened', { id = row.index }) end
  end,
  actions = {
    add_group = function(ctx)
      apply.block_add(game.get_player(ctx.player_index), ctx.props.platform_index, ctx.props.row.index)
    end,
  },
  render = function(ctx)
    local props = ctx.props
    local row = props.row
    local children
    if row then
      children = {
        {
          component = AssignmentSettings.name, key = 'settings',
          props = {
            platform_index = props.platform_index, assignment_id = row.index, width = props.width, kind = row.kind,
            from_names = row.from_names, to_names = row.to_names, place_options = row.place_options,
            source = row.source, sink = row.sink, supply = row.supply, proxy = row.proxy,
          },
        },
        groups(props, row),
        status(row, props.width, props.platform_index),
      }
    else
      children = {{
        type = 'label', key = 'empty', caption = { constants.PREFIX .. '.assignments-empty' }, raise_hover_events = true,
        style_mods = { single_line = false, maximal_width = props.width },
      }}
    end
    return {
      type = 'flow', name = 'shm_ol_assignment_config_' .. props.platform_index, direction = 'vertical', raise_hover_events = true,
      style_mods = { vertical_spacing = layout.SECTION_GAP, width = props.width },
      children = children,
    }
  end,
}

gui.define(AssignmentEditor.name, AssignmentEditor)
return AssignmentEditor
