-- Native acceptance of the v2 detail on two platforms: one seeded with v2
-- filters as map data, one legacy with the player's tagged groups only.
-- The list shows registry filters only and "+ Filter" exists on both; the
-- first filter takes the legacy hub over. A selected row is a toggled
-- button; the pencil opens the inline name field and the type strip; a
-- type change from the strip moves the sections in place and keeps the
-- items; the board swaps two items by pick-up and drop. Clicks are native;
-- text edits go through the dev-only production path, state is read through
-- the game API and the dev-only probe.
--
-- The host captures by its own tick while the actions run by simulation
-- ticks. A slow simulation (low FPS, power saving) lags behind by up to 4x,
-- so the capture timers carry that margin; the event order stays the same
-- at both speeds.
local scenario = {
  name = "orbital-v2",
  capture = {before = 540, after = 8160},
  result_at = 2000
}
local OWNER = "shm-orbital-logistics"
local PREFIX = "⚙ Orbital Logistics — v2 "
local LEGACY_RESERVE = "Legacy reserve [reserve]"
local LEGACY_DEPOT = "Legacy depot [depot:nauvis;up;proxy]"
local platform
local hub
local legacy
local legacy_hub
local negative
local renamed_caption
local transport_status
local interim = {}

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function card(player, value)
  return assert(find(player.gui.screen.shm_ol_overview, "shm_ol_row_" .. value.index), "Production platform row is missing")
end

local function element(player, name)
  return assert(find(card(player, platform), name), "Production control is missing: " .. name)
end

--- Filter rows of one platform's list: every row keeps a name button
--- shm_ol_filter_name_<platform>_<id>.
local function filter_row_count(root, index)
  local count = 0
  if not (root and root.valid) then return count end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.match(child.name, "^shm_ol_filter_name_" .. index .. "_%d+$") then
      count = count + 1
    end
    count = count + filter_row_count(child, index)
  end
  return count
end

local function check(list, name, expected, actual)
  list[#list + 1] = {name = name, expected = expected, actual = actual}
end

--- A board slot by row. A filled slot is a sprite button named
--- <prefix>__slot_<row>; an empty one is a choose-elem-button named
--- <prefix>__slot_<row>_<bump>.
local function board_slot(root, prefix, row)
  if not (root and root.valid) then return nil end
  local filled = "^" .. prefix .. "__slot_" .. row .. "$"
  local empty = "^" .. prefix .. "__slot_" .. row .. "_%d+$"
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and (string.match(child.name, filled) or string.match(child.name, empty)) then
      return child
    end
    local found = board_slot(child, prefix, row)
    if found then return found end
  end
  return nil
end

local function board_slot_count(root, prefix)
  local count = 0
  if not (root and root.valid) then return count end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.match(child.name, "^" .. prefix .. "__slot_%d+_?%d*$") then
      count = count + 1
    end
    count = count + board_slot_count(child, prefix)
  end
  return count
end

--- Locale key of the selected filter's single status line.
local function status_key(root)
  local label = find(root, "shm_ol_filter_status")
  return label and label.caption[4] and label.caption[4][1] or "<missing>"
end

local function probe()
  return helpers.json_to_table(remote.call("shm-orbital-ui-tests", "debug_v2"))
end

local function atom(value)
  return value == nil and "<nil>" or value
end

--- The section of a group that belongs to the hub.
local function hub_section(group_name, value)
  local owner = value or hub
  local group = owner.force.get_logistic_group(group_name)
  if not group then return nil end
  for _, member in pairs(group.members) do
    if member.valid and member.owner == owner then return member end
  end
  return nil
end

--- JSON of the slot holding `item_name` in the group's section of a hub.
--- The game reads the default request source (planet) back as nil: the
--- default is written out, any other source comes as is.
local function slot_json(group_name, item_name, value)
  local section = hub_section(group_name, value)
  if not section then return "<missing>" end
  for _, slot in pairs(section.filters) do
    if slot.value and slot.value.name == item_name then
      return helpers.table_to_json({
        atom(slot.value.name), atom(slot.min), atom(slot.request_from or "planet"),
        atom(slot.import_from and slot.import_from.name or nil)
      })
    end
  end
  return "<no " .. item_name .. ">"
end

local function group_exists(name)
  return hub.force.get_logistic_group(name) ~= nil
end

local function has_group(value, name)
  for _, group in pairs(probe().platforms) do
    if group.unit == value.hub.unit_number then
      for _, candidate in pairs(group.groups) do
        if candidate == name then return true end
      end
    end
  end
  return false
end

local function trace(value)
  for _, group in pairs(probe().platforms) do
    if group.unit == value.hub.unit_number then return group end
  end
  return nil
end

--- Sorted names of the mod's v2 groups left on a hub: an orphan shows up here.
local function v2_groups(value)
  local names = {}
  for _, group in pairs(trace(value).groups) do
    if string.sub(group, 1, #PREFIX) == PREFIX then names[#names + 1] = group end
  end
  table.sort(names)
  return names
end

--- Sorted names of the mod's legacy service groups left on a hub.
local function legacy_service_groups(value)
  local names = {}
  for _, group in pairs(trace(value).groups) do
    if string.sub(group, 1, 3) == "⚙" and string.sub(group, 1, #PREFIX) ~= PREFIX then
      names[#names + 1] = group
    end
  end
  table.sort(names)
  return names
end

local function registry_filter(state, index, id)
  for _, filter in pairs(state.v2[tostring(index)].filters) do
    if filter.id == id then return filter end
  end
  return nil
end

local own, f1_req, f1_lock
local f2_req, f2_lock, f2_pull
local f1_renamed_req, f1_renamed_lock, f1_transport_req, f1_transport_lock
local f2_transport_req, f2_transport_lock, f3_req

local function put_slot(value, name, minimum, source)
  value.set_slot(1, {value = {type = "item", name = name, quality = "normal", comparator = "="}, min = minimum, request_from = source})
end

--- The production edit path with a renamed / retyped filter, as the inline
--- name field and the type strip send it.
local function edit_filter(player, index, id, patch)
  local filter = assert(registry_filter(probe(), index, id), "Filter is not registered")
  remote.call("shm-orbital-ui-tests", "debug_filter", player.index, index, {
    id = id,
    name = patch.name or filter.name,
    kind = patch.kind or filter.kind,
    source = filter.source,
    items = filter.items,
  })
end

function scenario.setup(player, options)
  assert(options.display_scale == 1, "orbital-v2 currently accepts display-scale 1 only")
  negative = options.negative
  local owner = remote.call("shm-orbital-ui-tests", "prepare_player", player.index)
  assert(owner == OWNER, "Setup did not create the production overview button")
  player.force.research_all_technologies()
  local value = assert(player.force.create_space_platform{
    name = "UI v2 probe", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  value.apply_starter_pack()
  value.paused = true
  hub = assert(value.hub)
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = false
  hub.get_inventory(defines.inventory.hub_main).clear()
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do sections.remove_section(index) end
  platform = value
  -- Seed v2 filters as map data: the group name is the carrier. The pass
  -- call runs the registry rediscovery, exactly like a mod update would.
  own = "p" .. platform.index .. " f"
  f1_req = PREFIX .. own .. "1 reserve req · Iron"
  f1_lock = PREFIX .. own .. "1 reserve lock · Iron"
  f2_req = PREFIX .. own .. "2 depot req · Copper"
  f2_lock = PREFIX .. own .. "2 depot lock · Copper"
  f2_pull = PREFIX .. own .. "2 depot pull · Copper"
  f3_req = PREFIX .. own .. "3 reserve req · Filter 3"
  f1_renamed_req = PREFIX .. own .. "1 reserve req · Iron renamed"
  f1_renamed_lock = PREFIX .. own .. "1 reserve lock · Iron renamed"
  f1_transport_req = PREFIX .. own .. "1 transport req · Iron renamed"
  f1_transport_lock = PREFIX .. own .. "1 transport lock · Iron renamed"
  f2_transport_req = PREFIX .. own .. "2 transport req · Copper"
  f2_transport_lock = PREFIX .. own .. "2 transport lock · Copper"
  local iron = assert(sections.add_section(f1_req))
  -- Two items: the board order follows item names (copper before iron).
  iron.set_slot(2, {value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="}, min = 100, request_from = "planet"})
  iron.set_slot(1, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 50, request_from = "planet"})
  local iron_lock = assert(sections.add_section(f1_lock))
  iron_lock.set_slot(1, {value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
  iron_lock.set_slot(2, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
  local copper = assert(sections.add_section(f2_req))
  copper.set_slot(1, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 50, request_from = "planet"})
  local copper_lock = assert(sections.add_section(f2_lock))
  copper_lock.set_slot(1, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
  -- A legacy platform: only tagged player's groups, no registry filters.
  legacy = assert(player.force.create_space_platform{
    name = "UI v2 legacy", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  legacy.apply_starter_pack()
  legacy.paused = true
  legacy_hub = assert(legacy.hub)
  legacy_hub.request_missing_construction_materials = false
  legacy_hub.get_inventory(defines.inventory.hub_main).clear()
  local legacy_sections = legacy_hub.get_logistic_sections()
  for index = legacy_sections.sections_count, 1, -1 do legacy_sections.remove_section(index) end
  put_slot(assert(legacy_sections.add_section(LEGACY_RESERVE)), "iron-plate", 100, "planet")
  put_slot(assert(legacy_sections.add_section(LEGACY_DEPOT)), "copper-plate", 50, "planet")
  remote.call(OWNER, "pass")
end

scenario.actions = {
  {id = "open", locate_at = 30, click_at = 45, element = function(player)
    return assert(find(player.gui.top, "shm_ol_overview_button"), "Production overview button is missing")
  end},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    return assert(find(card(player, platform), "shm_ol_row_toggle"), "Production row toggle is missing")
  end},
  {id = "select-depot", locate_at = 560, click_at = 590, element = function(player)
    return element(player, "shm_ol_filter_name_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the selected row is a toggled name button", true,
      (find(row, "shm_ol_filter_name_" .. platform.index .. "_2") or {}).toggled)
    check(interim, "the other row is not toggled", false,
      (find(row, "shm_ol_filter_name_" .. platform.index .. "_1") or {}).toggled or false)
    check(interim, "the depot filter pane shows the supply segment", true,
      find(row, "shm_ol_v2_supply_" .. platform.index .. "_2") ~= nil)
    check(interim, "the pane hides the source segment for a depot", true,
      find(row, "shm_ol_v2_source_" .. platform.index .. "_2") == nil)
  end},
  {id = "supply", locate_at = 680, click_at = 710, element = function(player)
    local button = element(player, "shm_ol_v2_supply_" .. platform.index .. "_2__2")
    if negative then button.enabled = false end
    return button
  end, after = function(player)
    check(interim, "supply planet removes the up request group", false, group_exists(f2_req))
    check(interim, "supply planet removes the up lock group", false, group_exists(f2_lock))
    check(interim, "supply planet creates the pull group", true, group_exists(f2_pull))
    check(interim, "the pull slot requests platforms at this orbit",
      '["copper-plate",50,"platforms","nauvis"]', slot_json(f2_pull, "copper-plate"))
    check(interim, "the chosen supply option is toggled", true,
      (find(card(player, platform), "shm_ol_v2_supply_" .. platform.index .. "_2__2") or {}).toggled)
  end},
  {id = "proxy", locate_at = 800, click_at = 830, element = function(player)
    return element(player, "shm_ol_v2_proxy_" .. platform.index .. "_2")
  end, after = function()
    check(interim, "the proxy checkbox drives the hub providing flag", true, hub.providing_to_other_platforms)
  end},
  {id = "edit", locate_at = 920, click_at = 950, element = function(player)
    return element(player, "shm_ol_filter_pencil_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the pencil shows the type strip", true,
      (find(row, "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the pencil shows the inline name field", true,
      (find(row, "shm_ol_filter_edit_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the name button hides while editing", false,
      (find(row, "shm_ol_filter_name_" .. platform.index .. "_2") or {}).visible or false)
    check(interim, "the pencil is toggled while editing", true,
      (find(row, "shm_ol_filter_pencil_" .. platform.index .. "_2") or {}).toggled)
    -- The edited filter is a depot: the third glyph of the strip is toggled.
    check(interim, "the strip marks the current type", "false,false,true", table.concat({
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_reserve") or {}).toggled),
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_transport") or {}).toggled),
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_depot") or {}).toggled),
    }, ","))
  end},
  {id = "kind", locate_at = 1040, click_at = 1070, element = function(player)
    return element(player, "shm_ol_filter_pick_" .. platform.index .. "_2_transport")
  end, after = function()
    check(interim, "a type change removes the groups of the old type", false,
      group_exists(f2_req) or group_exists(f2_lock) or group_exists(f2_pull))
    check(interim, "a type change moves the item section in place", '["copper-plate",50,"planet","<nil>"]',
      slot_json(f2_transport_req, "copper-plate"))
    check(interim, "a type change writes the lock of the new type", true, group_exists(f2_transport_lock))
    check(interim, "after the type change the hub keeps exactly the mod's groups", table.concat({
      f1_lock, f1_req, f2_transport_lock, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
    local filter = registry_filter(probe(), platform.index, 2)
    check(interim, "the type change keeps the items", "transport/1/copper-plate/50",
      filter.kind .. "/" .. #filter.items .. "/" .. filter.items[1].name .. "/" .. filter.items[1].min)
  end},
  {id = "add", locate_at = 1160, click_at = 1190, element = function(player)
    return element(player, "shm_ol_filter_add_" .. platform.index)
  end, after = function(player)
    check(interim, "the add button lists the new filter at once", 3, filter_row_count(card(player, platform), platform.index))
    check(interim, "the add button registers an empty filter without hub sections", false, group_exists(f3_req))
    edit_filter(player, platform.index, 1, {name = "Iron renamed"})
    check(interim, "a rename removes the groups under the old name", false, group_exists(f1_req) or group_exists(f1_lock))
    check(interim, "a rename keeps the request section in place under the new name", '["iron-plate",100,"planet","<nil>"]',
      slot_json(f1_renamed_req, "iron-plate"))
    check(interim, "a rename moves the lock section", true, group_exists(f1_renamed_lock))
    edit_filter(player, platform.index, 1, {kind = "transport"})
    check(interim, "a kind change removes the groups of the old kind", false,
      group_exists(f1_renamed_req) or group_exists(f1_renamed_lock) or group_exists(f1_req) or group_exists(f1_lock))
    check(interim, "a kind change keeps the request section in place", '["iron-plate",100,"planet","<nil>"]',
      slot_json(f1_transport_req, "iron-plate"))
    check(interim, "after the rename and kind change the hub keeps exactly the mod's groups", table.concat({
      f1_transport_lock, f1_transport_req, f2_transport_lock, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
  end},
  {id = "select-first", locate_at = 1280, click_at = 1310, element = function(player)
    return element(player, "shm_ol_filter_name_" .. platform.index .. "_1")
  end, after = function(player)
    local board = "shm_ol_v2_quota_" .. platform.index .. "_1"
    check(interim, "the first filter's board lists the items by name", "item/copper-plate,item/iron-plate",
      (board_slot(card(player, platform), board, 1) or {}).sprite .. "," .. (board_slot(card(player, platform), board, 2) or {}).sprite)
    check(interim, "a selected row leaves editing on the other row", false,
      (find(card(player, platform), "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible or false)
  end},
  {id = "take", locate_at = 1400, click_at = 1430, element = function(player)
    return element(player, "shm_ol_v2_quota_" .. platform.index .. "_1__slot_1")
  end, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota_" .. platform.index .. "_1"
    check(interim, "a pick-up toggles its own slot", true, (board_slot(row, board, 1) or {}).toggled)
    check(interim, "a pick-up shows the moving hint", true, (find(row, board .. "__moving") or {}).visible)
    check(interim, "a pick-up turns empty slots into drop targets", "sprite-button", (board_slot(row, board, 3) or {}).type)
  end},
  {id = "put", locate_at = 1520, click_at = 1550, element = function(player)
    return element(player, "shm_ol_v2_quota_" .. platform.index .. "_1__slot_2")
  end, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota_" .. platform.index .. "_1"
    check(interim, "a drop swaps the two items", "item/iron-plate,item/copper-plate",
      (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
    check(interim, "the moving hint is gone", true, find(row, board .. "__moving") == nil)
    check(interim, "empty slots are pickers again", "choose-elem-button", (board_slot(row, board, 3) or {}).type)
    check(interim, "the swap rewrites the hub section with the same values",
      '["iron-plate",100,"planet","<nil>"]|["copper-plate",50,"planet","<nil>"]',
      slot_json(f1_transport_req, "iron-plate") .. "|" .. slot_json(f1_transport_req, "copper-plate"))
    local filter = registry_filter(probe(), platform.index, 1)
    check(interim, "the registry keeps the swapped order", "iron-plate,copper-plate",
      filter.items[1].name .. "," .. filter.items[2].name)
  end},
  {id = "collapse", locate_at = 1640, click_at = 1670, element = function(player)
    local row = assert(find(card(player, platform), "shm_ol_filter_name_" .. platform.index .. "_1"), "Renamed row is missing")
    renamed_caption = row.caption
    transport_status = status_key(card(player, platform))
    return assert(find(card(player, platform), "shm_ol_row_toggle"), "Production row toggle is missing")
  end},
  {id = "expand-legacy", locate_at = 1760, click_at = 1790, element = function(player)
    return assert(find(card(player, legacy), "shm_ol_row_toggle"), "Legacy row toggle is missing")
  end, after = function(player)
    local trace_value = trace(legacy)
    check(interim, "the legacy platform keeps its own service section before the first filter", true, trace_value.own)
    check(interim, "the legacy platform keeps its resolver state before the first filter", true, trace_value.state)
    check(interim, "the legacy platform keeps a directed depot before the first filter", true,
      probe().depot_hubs[tostring(legacy_hub.unit_number)] ~= nil)
    check(interim, "the legacy platform lists no filters", 0, filter_row_count(card(player, legacy), legacy.index))
    check(interim, "the legacy platform offers the add button", true,
      find(card(player, legacy), "shm_ol_filter_add_" .. legacy.index) ~= nil)
  end},
  {id = "add-first", locate_at = 1880, click_at = 1910, element = function(player)
    return assert(find(card(player, legacy), "shm_ol_filter_add_" .. legacy.index), "Production add button is missing")
  end, after = function(player)
    local state = probe()
    local trace_value = trace(legacy)
    local row = card(player, legacy)
    check(interim, "the first filter registers on the legacy platform", 1, #(state.v2[tostring(legacy.index)].filters))
    check(interim, "the new filter starts with the default name", "Filter 1", registry_filter(state, legacy.index, 1).name)
    check(interim, "takeover removes the legacy service section", false, trace_value.own)
    check(interim, "takeover clears the resolver state", false, trace_value.state)
    check(interim, "takeover clears the orbit trace", false, trace_value.orbit)
    check(interim, "takeover drops the directed depot state", false, state.depot_hubs[tostring(legacy_hub.unit_number)] ~= nil)
    check(interim, "the player's reserve group stays on the hub", true, has_group(legacy, LEGACY_RESERVE))
    check(interim, "the player's depot group stays on the hub", true, has_group(legacy, LEGACY_DEPOT))
    check(interim, "an empty first filter leaves no service groups", "",
      table.concat(v2_groups(legacy), "|") .. table.concat(legacy_service_groups(legacy), "|"))
    check(interim, "the new filter is listed at once", 1, filter_row_count(row, legacy.index))
    check(interim, "the new selected row is a toggled button", true,
      (find(row, "shm_ol_filter_name_" .. legacy.index .. "_1") or {}).toggled)
    check(interim, "the new row is not in the editing mode", false,
      (find(row, "shm_ol_filter_edit_" .. legacy.index .. "_1") or {}).visible or false)
  end}
}

function scenario.frame(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  return {x = frame.location.x, y = frame.location.y, width = frame.style.minimal_width, height = frame.style.minimal_height}
end

function scenario.reference_title(player)
  local title = assert(player.gui.screen.shm_ol_overview).children[1].children[1]
  assert(title.type == "label" and title.get_mod() == OWNER, "Production title is missing")
  return {caption = title.caption, style = title.style.name}
end

function scenario.before(player)
  local checks = {}
  local row = card(player, platform)
  local board = "shm_ol_v2_quota_" .. platform.index .. "_1"
  check(checks, "production mod is loaded", true, script.active_mods[OWNER] ~= nil)
  check(checks, "expanded platform row belongs to the production mod", OWNER, row.get_mod())
  check(checks, "platform row is expanded by native input", true, find(row, "shm_ol_row_detail") ~= nil)
  check(checks, "rediscovery registered the seeded filters", 2, filter_row_count(row, platform.index))
  check(checks, "the first row is selected and toggled", true,
    (find(row, "shm_ol_filter_name_" .. platform.index .. "_1") or {}).toggled)
  check(checks, "no row is being edited before a click", false,
    (find(row, "shm_ol_filter_edit_" .. platform.index .. "_1") or {}).visible or false)
  check(checks, "the reserve pane shows the source segment", true,
    find(row, "shm_ol_v2_source_" .. platform.index .. "_1") ~= nil)
  check(checks, "the add button is rendered without a click", true,
    find(row, "shm_ol_filter_add_" .. platform.index) ~= nil)
  check(checks, "the legacy giving block is gone", true, find(row, "shm_ol_now") == nil)
  check(checks, "hub providing starts from the seeded state", false, hub.providing_to_other_platforms)
  check(checks, "the iron request slot survived rediscovery", '["iron-plate",100,"planet","<nil>"]', slot_json(f1_req, "iron-plate"))
  check(checks, "the item board shows the items and the empty rest of the row", 10, board_slot_count(row, board))
  check(checks, "the board lists the items by name", "item/copper-plate,item/iron-plate",
    (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
  local first = find(row, board .. "__min_1")
  local second = find(row, board .. "__min_2")
  check(checks, "the minimum sits inside each board slot", "50,100",
    (first and first.text or "<missing>") .. "," .. (second and second.text or "<missing>"))
  check(checks, "the board has no add-item button or per-row trash", true,
    find(row, board .. "__add_0") == nil and find(row, board .. "__remove_1") == nil)
  check(checks, "the empty slot is a picker without a minimum field", "choose-elem-button",
    (board_slot(row, board, 3) or {}).type)
  check(checks, "the state is one status line", "shm-orbital-logistics.state-reserve-planet", status_key(row))
  return checks
end

function scenario.checks(player, observed)
  local checks = {}
  for _, value in ipairs(interim) do checks[#checks + 1] = value end
  local names, owned = {}, true
  for _, event in ipairs(observed) do
    names[#names + 1] = event.name
    owned = owned and event.owner == OWNER
  end
  check(checks, "all native clicks hit real production targets", table.concat({
    "shm_ol_overview_button", "shm_ol_row_toggle",
    "shm_ol_filter_name_" .. platform.index .. "_2",
    "shm_ol_v2_supply_" .. platform.index .. "_2__2",
    "shm_ol_v2_proxy_" .. platform.index .. "_2",
    "shm_ol_filter_pencil_" .. platform.index .. "_2",
    "shm_ol_filter_pick_" .. platform.index .. "_2_transport",
    "shm_ol_filter_add_" .. platform.index,
    "shm_ol_filter_name_" .. platform.index .. "_1",
    "shm_ol_v2_quota_" .. platform.index .. "_1__slot_1",
    "shm_ol_v2_quota_" .. platform.index .. "_1__slot_2",
    "shm_ol_row_toggle", "shm_ol_row_toggle",
    "shm_ol_filter_add_" .. legacy.index
  }, ","), table.concat(names, ","))
  check(checks, "all on_gui_click events belong to the production mod", true, owned)
  check(checks, "the proxy flag stays on after the checkbox", true, hub.providing_to_other_platforms)
  check(checks, "the renamed filter is listed under its new name", "Iron renamed", renamed_caption or "<missing>")
  check(checks, "the transport status follows its places", "shm-orbital-logistics.state-transport-open", transport_status or "<missing>")
  local state = probe()
  check(checks, "the registry keeps the two seeded filters and the added one", 3, #state.v2[tostring(platform.index)].filters)
  check(checks, "the legacy platform ends with one filter", 1, #state.v2[tostring(legacy.index)].filters)
  return checks
end

return scenario
