local filters = require('prototypes.filters')
local pods = require('prototypes.pods')
local dispatcher = require('prototypes.dispatcher')
local legacy_cleanup = require('prototypes.legacy_cleanup')
local section_cleanup = require('prototypes.section_cleanup')
local group_holders = require('prototypes.group_holders')

local controller = {}

controller.SETTING = filters.SETTING

controller.SLICES = 6
controller.SLICE_TICKS = 10

controller.meter = nil

local portions = nil
local unscanned = controller.SLICES

local function rebuild_portions(all, names)
  local managed = {}
  for part = 0, controller.SLICES - 1 do
    managed[part] = {}
  end
  local by_index, recovered = {}, {}
  for _, platform in ipairs(all) do
    local index = platform.index
    by_index[index] = platform
    if filters.managed(platform) then
      local list = managed[index % controller.SLICES]
      list[#list + 1] = platform
      if names and filters.recover_groups(platform, names) then recovered[#recovered + 1] = platform end
      dispatcher.index(platform)
    end
  end
  if #recovered > 0 then filters.finish_recovery(recovered, names) end
  portions = { managed = managed, by_index = by_index }
end

function controller.on_assignment_changed(platform, membership_changed)
  if filters.enabled() then
    dispatcher.index(platform)
  end
  if membership_changed ~= false then portions = nil end
end

local function platforms()
  local list = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      local hub = platform.valid and platform.hub
      if hub and hub.valid and platform.scheduled_for_deletion == 0 then
        list[#list + 1] = platform
      end
    end
  end
  return list
end

local function sweep()
  local list = platforms()
  local alive = {}
  for _, platform in ipairs(list) do
    alive[platform.index] = true
  end
  dispatcher.prune(alive)
  group_holders.prune(alive)
  return list
end

function controller.pass()
  filters.migrate()
  filters.rewrite_all(true)
  filters.flush_group_updates()
  if not filters.enabled() then
    return
  end
  local all = sweep()
  rebuild_portions(all, {})
  for _, platform in ipairs(all) do
    if filters.managed(platform) then filters.apply(platform, true) end
  end
  unscanned = 0
  filters.circle_done()
  dispatcher.pass(portions, game.tick)
end

function controller.slice(event)
  filters.flush_group_updates()
  if not filters.enabled() then
    return
  end
  local slice = math.floor(event.tick / controller.SLICE_TICKS) % controller.SLICES
  if slice == 0 then
    local meter = controller.meter and controller.meter('slice-circle')
    local all = sweep()
    rebuild_portions(all, {})
    if meter then meter() end
  end
  if not portions then
    rebuild_portions(platforms())
  end
  local meter = controller.meter and controller.meter('slice-managed')
  for _, platform in ipairs(portions.managed[slice]) do
    if platform.valid then filters.apply(platform, true) end
  end
  if unscanned > 0 then
    unscanned = unscanned - 1
    if unscanned == 0 then
      filters.circle_done()
    end
  end
  if meter then meter() end
  meter = controller.meter and controller.meter('slice-dispatch')
  dispatcher.pass(portions, event.tick)
  if meter then meter() end
end

function controller.on_platform_changed(event)
  local platform = event.platform
  if not (platform and platform.valid and platform.scheduled_for_deletion == 0 and filters.managed(platform)) then return end
  if not filters.enabled() then
    filters.locate(platform)
    return
  end
  dispatcher.index(platform)
  filters.apply(platform, true)
end

function controller.release_all()
  pods.settle_pending()
  dispatcher.reset()
  filters.release_all()
  portions = nil
end

function controller.first_tick()
  local result = section_cleanup.first_tick()
  filters.rewrite_all(true)
  filters.restore_group_usage()
  return result
end

function controller.migrate()
  section_cleanup.run('at the migration')
  legacy_cleanup.run()
  filters.migrate()
  if filters.enabled() then
    filters.rewrite_all()
  else
    filters.release_all(true)
  end
  unscanned = 0
  filters.circle_done()
  dispatcher.reset()
  portions = nil
end

function controller.on_configuration_changed()
  controller.migrate()
end

function controller.on_setting_changed(event)
  if event.setting ~= controller.SETTING then
    return
  end
  if filters.enabled() then
    controller.migrate()
    controller.pass()
  else
    controller.release_all()
  end
end

return controller
