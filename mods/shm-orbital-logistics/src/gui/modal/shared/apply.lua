-- Domain application path for section purpose choices and depot settings.
-- Game-coupled on purpose: feat layer owns domain actions; components call
-- these from their action handlers, never from render.

local tags = require('prototypes.tags')
local groups = require('prototypes.groups')
local controller = require('prototypes.controller')
local constants = require('src.gui.modal.shared.constants')
local detail_model = require('src.gui.modal.shared.detail_model')

local apply = {}

local function platform_of(player, index)
  if index == nil then
    return nil
  end
  local platform = player.force.platforms[index]
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    return platform
  end
  return nil
end

--- Shared tag application path: rename the whole group and resolve at once.
--- The per-second model refresh rebuilds the gui within the next second,
--- so the clicked element stays alive in the middle of its own event.
local function apply_tag(player, platform, index, section, tag)
  local fallback = platform.name .. ' #' .. index
  local name = groups.name_for(section, tag, fallback)
  if section.group == '' and tag == nil then
    return
  end
  local ok, reason = groups.rename(player.force, section, name)
  if not ok then
    player.print({ constants.PREFIX .. '.error-' .. reason })
  end
  controller.pass()
end

--- Apply a section row's purpose choice without migrating legacy depots
--- and without moving direction/proxy onto cargo or own reserve.
--- `places` is the sorted place-name array from the picker.
function apply.purpose(player, platform_index, section_index, kind, places)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  local hub = platform.hub
  local section = hub.get_logistic_sections().get_section(section_index)
  if not (section and section.is_manual) then
    return
  end
  local tag = detail_model.chosen_tag(kind, table.concat(places or {}, ','), tags.parse(section.group))
  -- "Cargo" without places is vanilla behavior; the tag changes nothing:
  -- leave the group name alone even if [cargo] is already there.
  if tag ~= nil and tag.kind == 'cargo' and tag.dests == nil then
    return
  end
  apply_tag(player, platform, section_index, section, tag)
end

--- A click is a deliberate legacy-to-managed transition: direction picks
--- down/proxy=true, proxy picks up/proxy=false. Places come from the tag.
function apply.depot_setting(player, platform_index, section_index, setting)
  local platform = platform_of(player, platform_index)
  if not platform then
    return
  end
  local section = platform.hub.get_logistic_sections().get_section(section_index)
  if not (section and section.is_manual) then
    return
  end
  local tag = tags.parse(section.group)
  if not (tag and tag.kind == 'depot') then
    return
  end
  if setting == 'direction' then
    tag.direction = tag.direction == 'down' and 'up' or 'down'
    if tag.proxy == nil then tag.proxy = true end
  else
    local proxy = tag.direction == nil or tag.proxy == true
    tag.direction = tag.direction or 'up'
    tag.proxy = not proxy
  end
  apply_tag(player, platform, section_index, section, tag)
end

return apply
