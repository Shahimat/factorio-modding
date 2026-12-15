local MODEL_VERSION = 2

local gui = require('gui-engine.init')
local constants = require('src.gui.modal.shared.constants')
local model_route = require('src.gui.model_route')
local detail_model = require('src.gui.modal.shared.detail_model')
local snapshot = require('prototypes.snapshot')
local filters = require('prototypes.filters')
local items_available = require('prototypes.items_available')
local item = require('prototypes.item')

local model = {}
local engine
local data

function model.create()
  return { version = MODEL_VERSION, forces = {}, players = {}, catalogs = {} }
end

function model.attach(instance, saved)
  engine, data = instance, saved
end

local function editing_slot(props)
  local slot = { pos = props.pos, item = props.item, quality = props.quality or item.NORMAL_QUALITY, guard = props.block_guard }
  return { [props.platform] = { [props.assignment] = { [props.block] = slot } } }
end

function model.migrate()
  if not data or data.version == MODEL_VERSION then return end
  local players = data.players or {}
  local catalogs = {}
  for _, record in pairs(engine.state.instances) do
    if record.type == 'Modal' and record.props.platforms then
      local path = record.props.platforms.path
      local player = not path and game.get_player(record.player_index)
      record.props.force_name = path and path[2] or player and player.force.name or ''
      record.props.platforms = nil
    end
  end
  for _, record in pairs(engine.state.instances) do
    if record.type == 'PlatformRow' then
      if record.state.expanded then
        local player = players[record.player_index] or {}
        local force = engine.state.instances[record.root].props.force_name
        player.expanded = player.expanded or {}
        player.expanded[force] = player.expanded[force] or {}
        player.expanded[force][record.key] = true
        players[record.player_index] = player
      end
      record.state.expanded = nil
    elseif record.type == 'PlatformDetail' and record.props.platform then
      local state, index = record.state, record.props.platform.index
      local id = state.selected and state.selected[index]
      local selection = { id = id }
      if id and state.editing and state.editing[index] == id then
        selection.mode = 'name'
      elseif id and state.picking and state.picking[index] == id then
        selection.mode = 'kind'
      end
      state.selection = selection
      state.selected, state.editing, state.picking, state.edit_name = nil, nil, nil, nil
    elseif record.type == 'Amount' and record.open then
      local player = players[record.player_index] or {}
      player.amount = editing_slot(record.props)
      players[record.player_index] = player
    end
  end
  for force_name, force in pairs(data.forces) do
    if force.platforms then
      force.ids, force.rows = {}, {}
      for _, platform in ipairs(force.platforms) do
        local id = platform.index
        force.ids[#force.ids + 1] = id
        force.rows[id] = {
          header = { index = id, name = platform.name, route = platform.route },
          departure = force.departures and force.departures[id],
        }
        for _, row in ipairs(platform.detail and platform.detail.assignments or {}) do
          detail_model.restore_row(row, force_name)
          if row.available then catalogs[force_name] = { filters = row.available, version = row.available_version } end
          row.available, row.available_version = nil, nil
        end
        if platform.detail then
          force.rows[id].detail = detail_model.project(platform.detail.assignments or {}, platform.detail.warnings)
        end
      end
      force.platforms, force.departures = nil, nil
    end
  end
  data.players, data.catalogs = players, catalogs
  data.version = MODEL_VERSION
  engine:refresh()
end

function model.force_ref(force_name, field)
  return gui.ref({ constants.MODEL_FORCES, force_name, field })
end

function model.row_ref(force_name, index, field)
  return gui.ref({ constants.MODEL_FORCES, force_name, 'rows', index, field })
end

function model.detail_ref(force_name, index, field, assignment_id)
  return gui.ref({ constants.MODEL_FORCES, force_name, 'rows', index, 'detail', field, assignment_id })
end

function model.catalog_path(force_name, field)
  return { 'catalogs', force_name, field }
end

function model.expanded_ref(player_index, force_name, platform_index)
  return gui.ref({ 'players', player_index, 'expanded', force_name, platform_index })
end

function model.amount_ref(player_index, platform, assignment, block)
  return gui.ref({ 'players', player_index, 'amount', platform, assignment, block })
end

function model.highlight_amount(player_index, props)
  engine.store:set({ 'players', player_index, 'amount' }, props and editing_slot(props))
end

local function usable(platform)
  return platform and platform.valid and platform.scheduled_for_deletion == 0
    and platform.hub and platform.hub.valid
end

local function detail_of(platform, planet_supplies)
  if not filters.managed(platform) then return detail_model.project({}) end
  planet_supplies = planet_supplies or {}
  return detail_model.build(platform, snapshot.of_hub(platform.hub, planet_supplies), planet_supplies)
end

local function refresh_catalog(force)
  local previous = data.catalogs[force.name]
  local version = items_available.version(force)
  if previous and previous.version == version then return false end
  return engine.store:set(model.catalog_path(force.name), { filters = items_available.of(force), version = version })
end

local function publish_detail(platform, planet_supplies)
  local detail = detail_of(platform, planet_supplies)
  if #detail.list > 0 then refresh_catalog(platform.force) end
  engine.store:set({ constants.MODEL_FORCES, platform.force.name, 'rows', platform.index, 'detail' }, detail)
end

local function include_player(forces, player)
  local name = player.force.name
  local expanded = forces[name] or {}
  forces[name] = expanded
  local view = data.players[player.index]
  local selections = view and view.expanded
  for index in pairs(selections and selections[name] or {}) do
    expanded[index] = true
  end
end

local function watched(opening_player)
  local forces = {}
  for _, player in pairs(game.simulation and game.players or game.connected_players) do
    if engine:window_open(constants.ROOT_KEY .. player.index) then
      include_player(forces, player)
    end
  end
  if opening_player then include_player(forces, opening_player) end
  return forces
end

local function read_row(platform, expanded, previous, planet_supplies)
  local route, departure = model_route.build(platform, previous and previous.departure)
  return {
    header = { index = platform.index, name = platform.name, route = route },
    departure = departure,
    detail = expanded and detail_of(platform, planet_supplies) or nil,
  }
end

local function rebuild(force, expanded)
  local previous = data.forces[force.name]
  local ids, rows = {}, {}
  local planet_supplies = {}
  local has_assignments = false
  for _, platform in pairs(force.platforms) do
    if usable(platform) then
      local index = platform.index
      ids[#ids + 1] = index
      local row = read_row(platform, expanded[index], previous and previous.rows and previous.rows[index], planet_supplies)
      rows[index] = row
      if row.detail and #row.detail.list > 0 then has_assignments = true end
    end
  end
  table.sort(ids)
  local catalog_changed = has_assignments and refresh_catalog(force)
  local rows_changed = engine.store:set({ constants.MODEL_FORCES, force.name }, { ids = ids, rows = rows })
  for _, index in ipairs(previous and previous.ids or {}) do
    if not rows[index] then
      for player_index, view in pairs(data.players) do
        local selected = view.expanded and view.expanded[force.name]
        if selected and selected[index] then
          engine.store:set({ 'players', player_index, 'expanded', force.name, index }, nil)
        end
      end
    end
  end
  return rows_changed or catalog_changed
end

function model.refresh_force(force_name, opening_player)
  if not engine then return end
  model.migrate()
  local force = game.forces[force_name]
  if force then
    return rebuild(force, watched(opening_player)[force_name] or {})
  end
end

function model.refresh_player_details(player)
  model.migrate()
  local view = data.players[player.index]
  local expanded = view and view.expanded and view.expanded[player.force.name]
  if not expanded then return end
  local supplies = {}
  for index in pairs(expanded) do
    local platform = player.force.platforms[index]
    if not usable(platform) then
      model.refresh_force(player.force.name, player)
      return
    end
    publish_detail(platform, supplies)
  end
end

function model.set_expanded(player_index, force_name, index, expanded)
  model.migrate()
  local player = game.get_player(player_index)
  if not player or player.force.name ~= force_name then return end
  if expanded then
    local platform = player.force.platforms[index]
    if not usable(platform) then return end
    publish_detail(platform)
  end
  engine.store:set({ 'players', player_index, 'expanded', force_name, index }, expanded or nil)
  if not expanded then
    local observers = watched()[force_name]
    if not (observers and observers[index]) then
      engine.store:set({ constants.MODEL_FORCES, force_name, 'rows', index, 'detail' }, nil)
    end
  end
end

function model.refresh_watched(force_name, index)
  if not engine then return end
  model.migrate()
  local expanded = watched()[force_name]
  local force = game.forces[force_name]
  if not expanded or not force then return end
  if not index then
    rebuild(force, expanded)
  elseif expanded[index] and usable(force.platforms[index]) then
    publish_detail(force.platforms[index])
  end
end

function model.refresh_all()
  if not engine then return false end
  model.migrate()
  local changed = false
  for name, expanded in pairs(watched()) do
    if rebuild(game.forces[name], expanded) then changed = true end
  end
  return changed
end

function model.on_platform_changed_state(event)
  local platform = event.platform
  if not (engine and platform and platform.valid and platform.force) then return end
  model.migrate()
  local name, index = platform.force.name, platform.index
  local expanded = watched()[name]
  if not expanded then return end
  local force = data.forces[name]
  local previous = force and force.rows and force.rows[index]
  if previous and usable(platform) then
    engine.store:set({ constants.MODEL_FORCES, name, 'rows', index }, read_row(platform, expanded[index], previous))
  else
    rebuild(platform.force, expanded)
  end
end

return model
