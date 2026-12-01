local filters = require('prototypes.filters')
local pods = require('prototypes.pods')
local dispatcher = require('prototypes.dispatcher')
local legacy_cleanup = require('prototypes.legacy_cleanup')

local controller = {}

controller.SETTING = 'shm-orbital-logistics-enabled'

local function enabled()
  return settings.global[controller.SETTING].value == true
end

local function dispatch(indexed, tick)
  dispatcher.pass(indexed, tick)
end

controller.SLICES = 6
controller.SLICE_TICKS = 10

controller.meter = nil

local portions = nil

local function rebuild_portions(all)
  local managed = {}
  for part = 0, controller.SLICES - 1 do
    managed[part] = {}
  end
  local indexed = {}
  for _, platform in ipairs(all) do
    local index = platform.index
    indexed[#indexed + 1] = { index = index, platform = platform }
    if filters.managed(platform) then
      local list = managed[index % controller.SLICES]
      list[#list + 1] = platform
      dispatcher.index(platform)
    end
  end
  portions = { managed = managed, indexed = indexed }
end

filters.changed_hook = function(platform)
  dispatcher.index(platform)
  portions = nil
end

local function has_platform(indexed, platform)
  local index = platform.index
  for _, entry in ipairs(indexed) do
    if entry.index == index then
      return true
    end
  end
  return false
end

local function platforms()
  local list = {}
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      if platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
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
  return list
end

local function apply(platform)
  if not filters.managed(platform) then
    return
  end
  local hub = filters.hub_of(platform)
  if hub and hub.valid then
    filters.apply(platform)
  end
end

function controller.pass()
  local all = sweep()
  filters.migrate()
  rebuild_portions(all)
  if not enabled() then
    return
  end
  for _, platform in ipairs(all) do
    apply(platform)
  end
  dispatch(portions.indexed, game.tick)
end

function controller.slice(event)
  local slice = math.floor(event.tick / controller.SLICE_TICKS) % controller.SLICES
  if slice == 0 then
    local meter = controller.meter and controller.meter('slice-circle')
    local all = sweep()
    rebuild_portions(all)
    if meter then meter() end
  end
  if not portions then
    rebuild_portions(platforms())
  end
  local meter = controller.meter and controller.meter('slice-managed')
  if enabled() then
    for _, platform in ipairs(portions.managed[slice]) do
      apply(platform)
    end
  end
  if meter then meter() end
  meter = controller.meter and controller.meter('slice-dispatch')
  if enabled() then dispatch(portions.indexed, event.tick) end
  if meter then meter() end
end

function controller.on_platform_changed(event)
  local platform = event.platform
  if platform and platform.valid and platform.hub and platform.hub.valid and platform.scheduled_for_deletion == 0 then
    filters.locate(platform)
    if not enabled() then
      return
    end
    apply(platform)
    dispatcher.index(platform)
    local indexed = portions and portions.indexed or nil
    if not indexed or not has_platform(indexed, platform) then
      rebuild_portions(platforms())
      indexed = portions.indexed
    end
    dispatcher.pass(indexed, event.tick)
  end
end

function controller.release_all()
  pods.settle_pending()
  dispatcher.reset()
  filters.release_all()
  portions = nil
end

function controller.migrate()
  legacy_cleanup.run()
  filters.migrate()
  filters.rewrite_all()
  dispatcher.reset()
end

function controller.on_configuration_changed()
  controller.migrate()
end

function controller.on_setting_changed(event)
  if event.setting ~= controller.SETTING then
    return
  end
  if settings.global[controller.SETTING].value then
    controller.migrate()
    controller.pass()
  else
    controller.release_all()
  end
end

return controller
