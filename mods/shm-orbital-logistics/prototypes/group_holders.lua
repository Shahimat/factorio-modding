local ENTITY = 'shm-ol-group-holder'
local SURFACE = 'shm-orbital-logistics-groups'
local EMPTY = {}

local holders = { NAME = ENTITY }

function holders.prototype()
  local chest = table.deepcopy(data.raw['logistic-container']['requester-chest'])
  chest.name = ENTITY
  chest.localised_name = { 'entity-name.requester-chest' }
  chest.hidden = true
  chest.hidden_in_factoriopedia = true
  chest.selectable_in_game = false
  chest.allow_copy_paste = false
  chest.minable, chest.next_upgrade, chest.fast_replaceable_group = nil, nil, nil
  chest.flags = { 'not-on-map', 'not-blueprintable', 'not-deconstructable' }
  chest.collision_mask = { layers = {} }
  chest.render_not_in_network_icon = false
  return chest
end

local function surface_of(state)
  if state.surface and state.surface.valid then return state.surface end
  local name, suffix = SURFACE, 1
  while game.surfaces[name] do
    suffix = suffix + 1
    name = SURFACE .. '-' .. suffix
  end
  local surface = game.create_surface(name, { autoplace_settings = {
    entity = { treat_missing_as_default = false }, decorative = { treat_missing_as_default = false },
  } })
  state.surface = surface
  for _, force in pairs(game.forces) do force.set_surface_hidden(surface, true) end
  return surface
end

function holders.on_force_created(event)
  local state = storage.group_holders
  if state and state.surface and state.surface.valid then event.force.set_surface_hidden(state.surface, true) end
end

local function new_chest(state, force)
  local surface = surface_of(state)
  local site = 1
  while state.chests[site] and state.chests[site].valid do site = site + 1 end
  local position = { x = (site - 1) % 32, y = math.floor((site - 1) / 32) }
  local chunk = { x = math.floor(position.x / 32), y = math.floor(position.y / 32) }
  if not surface.is_chunk_generated(chunk) then
    surface.request_to_generate_chunks(position, 0)
    surface.force_generate_chunk_requests()
  end
  local chest = surface.create_entity{ name = ENTITY, position = position, force = force }
  if not chest then return nil end
  state.chests[site] = chest
  chest.operable, chest.minable_flag, chest.destructible = false, false, false
  local sections = chest.get_logistic_sections()
  for i = sections.sections_count, 1, -1 do sections.remove_section(i) end
  return chest
end

local function seat(chest, name)
  local sections = chest.get_logistic_sections()
  local section = sections.add_section()
  if not section then return nil end
  section.active = false
  section.group = name
  return section
end

local function add_member(state, force, name)
  for _, chest in pairs(state.chests) do
    if chest.valid and chest.force == force then
      local member = seat(chest, name)
      if member then return member end
    end
  end
  local chest = new_chest(state, force)
  if not chest then return nil end
  local member = seat(chest, name)
  if not member then chest.destroy() end
  return member
end

local function unseat(member)
  if not member.valid then return end
  local owner = member.owner
  if owner and owner.valid and owner.name == ENTITY then
    local sections = owner.get_logistic_sections()
    sections.remove_section(member.index)
    if sections.sections_count == 0 then owner.destroy() end
  end
end

function holders.tracks(platform_index)
  local state = storage.group_holders
  return state ~= nil and state.platforms[platform_index] ~= nil
end

function holders.sync(platform, counts)
  local state = storage.group_holders
  local links = state and state.platforms[platform.index]
  if not links and not counts then return end
  if not state then
    state = { chests = {}, platforms = {} }
    storage.group_holders = state
  end
  if not links then
    links = {}
    state.platforms[platform.index] = links
  end
  local force = platform.force
  for name, members in pairs(links) do
    local wanted = counts and counts[name] or 0
    local kept = 0
    for i = 1, #members do
      local member = members[i]
      if kept < wanted and member.valid and member.group == name and member.owner.force == force then
        if member.active then member.active = false end
        kept = kept + 1
        if kept ~= i then members[kept] = member end
      else
        unseat(member)
      end
    end
    for i = #members, kept + 1, -1 do members[i] = nil end
    if kept == 0 then links[name] = nil end
  end
  for name, wanted in pairs(counts or EMPTY) do
    local members = links[name]
    if (not members or #members < wanted) and force.get_logistic_group(name) then
      members = members or {}
      links[name] = members
      while #members < wanted do
        local member = add_member(state, force, name)
        if not member then break end
        members[#members + 1] = member
      end
    end
  end
  if not next(links) then state.platforms[platform.index] = nil end
end

function holders.prune(alive)
  local state = storage.group_holders
  if not state then return end
  for index, links in pairs(state.platforms) do
    if not alive[index] then
      for _, members in pairs(links) do
        for _, member in ipairs(members) do unseat(member) end
      end
      state.platforms[index] = nil
    end
  end
  for site, chest in pairs(state.chests) do
    if not chest.valid then state.chests[site] = nil end
  end
end

function holders.reset_force(force)
  local state = storage.group_holders
  if not state then return false end
  if state.surface and state.surface.valid then force.set_surface_hidden(state.surface, true) end
  for site, chest in pairs(state.chests) do
    if chest.valid and chest.force == force then
      local sections = chest.get_logistic_sections()
      for i = sections.sections_count, 1, -1 do sections.remove_section(i) end
      chest.destroy()
      state.chests[site] = nil
    end
  end
  return true
end

function holders.release_all()
  holders.prune(EMPTY)
end

return holders
