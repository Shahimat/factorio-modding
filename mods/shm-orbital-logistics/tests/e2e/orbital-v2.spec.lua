-- Native acceptance of the v2 detail on two platforms: one seeded with v2
-- assignments as map data, one legacy with the player's tagged groups only.
-- The list shows registry assignments only under a header with the add icon
-- button; each row carries a red trash. A selected row is a toggled
-- button; the pencil opens the inline name field, the type glyph opens the
-- type strip, and a type chosen in the strip applies at once, closes the
-- strip, moves the sections in place and keeps the items; the source and
-- the depot supply are radio groups; the group trash is the pencil's square
-- right after it; removing the
-- first of two picked planets keeps the other one and the free slot; a
-- click on a filled board slot opens the amount window next to the slot,
-- with a slider of whole stacks; the pencil of a group opens the "Change
-- logistic group" window and the confirm path links a vanilla logistic
-- group that is not attached to the hub; Add group adds another group and
-- the trash removes any group; the trash removes an assignment; an empty
-- slot offers only the items the force can get; a click on a route stop
-- opens the planet in remote view and keeps the modal. Clicks are
-- native; the press-and-hold drag goes by the driver's drag step, the
-- pipette key (Q) by its control step; text edits, the typed group name,
-- the drop-down choice, the picks in the game's choosers and the quality
-- button of the amount window go through dev-only production paths, state
-- is read through the game API and the dev-only probe. The Enter key was
-- checked by one-off probes (behavior orbital-v2-detail-edits).
-- Sections follow the static scheme of specs/orbital-assignment-logic.md:
-- req is the planet request with the source planet in import_from, hold is
-- the pad lock; platform intake writes no section and the hub providing
-- flag stays off.
--
-- The host captures by its own tick while the actions run by simulation
-- ticks. A slow simulation (low FPS, power saving) lags behind by up to 4x,
-- so the capture timers carry that margin; the event order stays the same
-- at both speeds.
local scenario = {
  name = "orbital-v2",
  -- The host captures by its own ticks: the first shot stays between the
  -- checkpoint and the first click after it, as in the earlier timetable.
  -- Planet requests with import_from slow the simulation down to about a
  -- third of the host speed (engine-ui-simulations), so the last shot
  -- waits for the result at a fourfold lag with a margin.
  capture = {before = 540, after = 15900},
  result_at = 3910
}
local OWNER = "shm-orbital-logistics"
local PREFIX = "⚙ Orbital Logistics — v2 "
local LEGACY_RESERVE = "Legacy reserve [reserve]"
local LEGACY_DEPOT = "Legacy depot [depot:nauvis;up;proxy]"
-- A long schedule loop of the third platform, parked at its first stop:
-- sixteen stops do not fit the header, so the row shows a window of them.
local LOOP_STOPS = {
  "nauvis", "vulcanus", "nauvis", "fulgora", "nauvis", "gleba", "nauvis", "aquilo",
  "nauvis", "vulcanus", "nauvis", "fulgora", "nauvis", "gleba", "nauvis", "vulcanus",
}
local platform
local hub
local legacy
local legacy_hub
local loop
local negative
local renamed_caption
local transport_status
local interim = {}
local amount_location

-- Controller, surface and modal presence after the click on a route stop.
local planet_view
-- Controller, the platform surface, the opened hub, the modal and its
-- narrowed width after the click on a platform name.
local hub_view
-- The picked slot, its open amount window and the highlight before the
-- confirming click; the window and the highlight after it; the registry
-- entry of the pick as read before the drag.
local pick_view
local pick_closed
local picked_view
-- The inactive slot before its click (switched off, overlay, style), the
-- window and the hover of the overlay after it, the state after confirm.
local inactive_view
local inactive_click
local inactive_closed
local inactive_since
-- The press-and-hold drag: the item on its new slot, the vacated slot, the
-- absence of the amount window. The rare plate on the legacy board: the
-- slot look and tooltip, the registry, the hub section; the second modal
-- on it and the quality change.
local drag_view
local quality_view
local quality_window
local quality_closed
local quality_changed
-- The pipette: the planet icon in the (emulated) hand after the key over a
-- route stop, the From picker after a paste and after a replace, the hand
-- after the key away from the planets.
local pipette_planet
local pipette_place
local pipette_replace
local pipette_released
local pipette_unknown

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

--- Comma-joined types of the children of an element.
local function child_types(element)
  local kinds = {}
  for _, child in ipairs(element.children) do kinds[#kinds + 1] = child.type end
  return table.concat(kinds, ",")
end

--- Comma-joined checked states of the source radios of the first assignment.
local function source_states(player)
  local group = find(card(player, platform), "shm_ol_v2_source_" .. platform.index .. "_1")
  if not group then return "<missing>" end
  local states = {}
  for _, child in ipairs(group.children) do states[#states + 1] = tostring(child.state) end
  return table.concat(states, ",")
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

--- Stock and in-transit counts of a filled slot, read from its tooltip
--- (icon and name, a line break, the counts, a line break, the hints): the
--- counts line carries "On the platform: __1__ · In transit: __2__".
local function slot_counts(root, prefix, row)
  local slot = board_slot(root, prefix, row)
  local tooltip = slot and slot.tooltip or nil
  if type(tooltip) ~= "table" or type(tooltip[5]) ~= "table" then
    return "<missing>"
  end
  return tostring(tooltip[5][2]) .. "/" .. tostring(tooltip[5][3])
end

--- The "+" of a picker: the child of the picker's root whose name starts
--- with `<prefix>__add_`.
local function picker_add(root, prefix)
  if not (root and root.valid) then return nil end
  for _, child in pairs(root.children) do
    if type(child.name) == "string" and string.sub(child.name, 1, #prefix + 6) == prefix .. "__add_" then
      return child
    end
    local found = picker_add(child, prefix)
    if found then return found end
  end
  return nil
end

--- Style name of a filled slot: plain, outlined for cargo on the way or
--- red for a shortage.
local function slot_style(root, prefix, row)
  local slot = board_slot(root, prefix, row)
  return slot and slot.style and slot.style.name or "<missing>"
end

--- Qualities of the item in the sections of a hub whose group name contains
--- `pattern`: "quality/min" per slot, sorted.
local function hub_slot_quality(value, pattern, item_name)
  local list = {}
  local sections = value.hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    local section = sections.get_section(index)
    if type(section.group) == "string" and string.find(section.group, pattern, 1, true) then
      for _, slot in pairs(section.filters) do
        if slot.value and slot.value.name == item_name then
          list[#list + 1] = tostring(slot.value.quality or "normal") .. "/" .. tostring(slot.min)
        end
      end
    end
  end
  table.sort(list)
  return #list > 0 and table.concat(list, ",") or "<none>"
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

--- Items of a vanilla logistic group of the force: name@slot/min, sorted.
local function group_items(name)
  local group = hub.force.get_logistic_group(name)
  if not group then return "<missing>" end
  local list = {}
  for slot, filter in pairs(group.filters) do
    list[#list + 1] = (filter.value and filter.value.name or "?") .. "@" .. slot .. "/" .. tostring(filter.min)
  end
  table.sort(list)
  return table.concat(list, ",")
end

--- Hub sections assigned to a group: the mod's links must add none.
local function hub_group_sections(name)
  local count = 0
  local sections = hub.get_logistic_sections()
  for index = 1, sections.sections_count do
    if sections.get_section(index).group == name then count = count + 1 end
  end
  return count
end

--- Number of filters of a vanilla logistic group.
local function group_filter_count(name)
  local group = hub.force.get_logistic_group(name)
  local count = 0
  for _ in pairs(group and group.filters or {}) do
    count = count + 1
  end
  return count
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

local own, f1_req, f1_hold
local f2_req, f2_hold
local f1_renamed_req, f1_renamed_hold, f1_transport_req, f1_transport_hold
local f2_transport_req, f2_transport_hold, f3_req
local block_id
local linked_group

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
  -- The board counts normal-quality items only, as the assignments do: the
  -- hub holds 100 normal and 100 rare iron plates for that check.
  assert(hub.get_inventory(defines.inventory.hub_main).insert{name = "iron-plate", quality = "normal", count = 100} == 100,
    "Normal iron did not fit the hub")
  assert(hub.get_inventory(defines.inventory.hub_main).insert{name = "iron-plate", quality = "rare", count = 100} == 100,
    "Rare iron did not fit the hub")
  local sections = hub.get_logistic_sections()
  for index = sections.sections_count, 1, -1 do sections.remove_section(index) end
  platform = value
  -- Seed v2 assignments as map data: the group name is the carrier. The pass
  -- call runs the registry rediscovery, exactly like a mod update would.
  -- Sections follow the static scheme: req is the planet request with the
  -- source planet in import_from, hold is the pad lock.
  own = "p" .. platform.index .. " f"
  block_id = "_" .. platform.index .. "_1_1"
  f1_req = PREFIX .. own .. "1 reserve req_nauvis · Iron"
  f1_hold = PREFIX .. own .. "1 reserve hold · Iron"
  f2_req = PREFIX .. own .. "2 depot req_nauvis · Copper"
  f2_hold = PREFIX .. own .. "2 depot hold · Copper"
  f3_req = PREFIX .. own .. "3 reserve req_nauvis · Filter 3"
  f1_renamed_req = PREFIX .. own .. "1 reserve req_nauvis · Iron renamed"
  f1_renamed_hold = PREFIX .. own .. "1 reserve hold · Iron renamed"
  f1_transport_req = PREFIX .. own .. "1 transport req_nauvis · Iron renamed"
  f1_transport_hold = PREFIX .. own .. "1 transport hold · Iron renamed"
  f2_transport_req = PREFIX .. own .. "2 transport req_nauvis · Copper"
  f2_transport_hold = PREFIX .. own .. "2 transport hold · Copper"
  local iron = assert(sections.add_section(f1_req))
  -- Two items: the board order follows item names (copper before iron).
  iron.set_slot(2, {value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="}, min = 100, request_from = "planet", import_from = "nauvis"})
  iron.set_slot(1, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 50, request_from = "planet", import_from = "nauvis"})
  local iron_hold = assert(sections.add_section(f1_hold))
  iron_hold.set_slot(1, {value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
  iron_hold.set_slot(2, {value = {type = "item", name = "copper-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
  -- The second assignment keeps another item: one item belongs to one
  -- assignment of a hub, so the seeded pair must not share an item.
  local copper = assert(sections.add_section(f2_req))
  copper.set_slot(1, {value = {type = "item", name = "steel-plate", quality = "normal", comparator = "="}, min = 50, request_from = "planet", import_from = "nauvis"})
  local copper_hold = assert(sections.add_section(f2_hold))
  copper_hold.set_slot(1, {value = {type = "item", name = "steel-plate", quality = "normal", comparator = "="}, min = 0, request_from = "all"})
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
  -- A platform with a long schedule loop, parked at its first stop: the
  -- route bar of its row shows the loop and names the legs in words.
  loop = assert(player.force.create_space_platform{
    name = "UI v2 loop", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  loop.apply_starter_pack()
  loop.paused = true
  local records = {}
  for _, name in ipairs(LOOP_STOPS) do
    records[#records + 1] = {station = name, wait_conditions = {{type = "time", ticks = 600}}}
  end
  loop.schedule = {current = 1, records = records}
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
    check(interim, "the depot assignment pane shows the supply radio group", true,
      find(row, "shm_ol_v2_supply_" .. platform.index .. "_2") ~= nil)
    check(interim, "the pane hides the source radios for a depot", true,
      find(row, "shm_ol_v2_source_" .. platform.index .. "_2") == nil)
  end},
  {id = "supply", locate_at = 650, click_at = 670, element = function(player)
    local button = element(player, "shm_ol_v2_supply_" .. platform.index .. "_2__2")
    if negative then button.enabled = false end
    return button
  end, after = function(player)
    -- A depot supplied by platforms never orders from the planet: its
    -- planet request goes, the pad lock stays, no platform request is written.
    check(interim, "supply planet removes the planet request group", false, group_exists(f2_req))
    check(interim, "supply planet keeps the pad lock group", true, group_exists(f2_hold))
    check(interim, "supply planet writes no platform request", false,
      group_exists(PREFIX .. own .. "2 depot pull · Copper"))
    local supply = find(card(player, platform), "shm_ol_v2_supply_" .. platform.index .. "_2")
    check(interim, "the chosen supply radio is the only one checked", "radiobutton/radiobutton/true,false",
      supply and (supply.children[2].type .. "/" .. supply.children[1].type .. "/"
        .. tostring(supply.children[2].state) .. "," .. tostring(supply.children[1].state)) or "<missing>")
  end},
  {id = "proxy", locate_at = 740, click_at = 760, element = function(player)
    return element(player, "shm_ol_v2_proxy_" .. platform.index .. "_2")
  end, after = function()
    check(interim, "the proxy checkbox leaves the hub providing flag off", false, hub.providing_to_other_platforms)
  end},
  {id = "edit", locate_at = 830, click_at = 850, element = function(player)
    return element(player, "shm_ol_filter_pencil_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the pencil shows the inline name field", true,
      (find(row, "shm_ol_filter_edit_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the name button hides while editing", false,
      (find(row, "shm_ol_filter_name_" .. platform.index .. "_2") or {}).visible or false)
    check(interim, "the pencil is toggled while editing", true,
      (find(row, "shm_ol_filter_pencil_" .. platform.index .. "_2") or {}).toggled)
    -- The type strip is a mode of its own: the pencil does not open it.
    check(interim, "the pencil keeps the type strip closed", false,
      (find(row, "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible or false)
    check(interim, "the type glyph is not toggled by the pencil", false,
      (find(row, "shm_ol_filter_kind_" .. platform.index .. "_2") or {}).toggled or false)
  end},
  {id = "pick", locate_at = 900, click_at = 920, element = function(player)
    return element(player, "shm_ol_filter_kind_" .. platform.index .. "_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the type glyph shows the type strip", true,
      (find(row, "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the type glyph closes the inline name field", false,
      (find(row, "shm_ol_filter_edit_" .. platform.index .. "_2") or {}).visible or false)
    check(interim, "the name button is back with the strip open", true,
      (find(row, "shm_ol_filter_name_" .. platform.index .. "_2") or {}).visible)
    check(interim, "the pencil is not toggled by the type glyph", false,
      (find(row, "shm_ol_filter_pencil_" .. platform.index .. "_2") or {}).toggled or false)
    check(interim, "the type glyph is toggled with the strip open", true,
      (find(row, "shm_ol_filter_kind_" .. platform.index .. "_2") or {}).toggled)
    -- The edited filter is a depot: the third glyph of the strip is toggled.
    check(interim, "the strip marks the current type", "false,false,true", table.concat({
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_reserve") or {}).toggled),
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_transport") or {}).toggled),
      tostring((find(row, "shm_ol_filter_pick_" .. platform.index .. "_2_depot") or {}).toggled),
    }, ","))
  end},
  {id = "kind", locate_at = 950, click_at = 970, element = function(player)
    return element(player, "shm_ol_filter_pick_" .. platform.index .. "_2_transport")
  end, after = function(player)
    -- A click on a type applies it at once and closes the strip.
    check(interim, "the type change closes the strip", false,
      (find(card(player, platform), "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible or false)
    check(interim, "a type change removes the groups of the old type", false,
      group_exists(f2_req) or group_exists(f2_hold) or group_exists(PREFIX .. own .. "2 depot pull · Copper"))
    check(interim, "a type change moves the item section in place", '["steel-plate",50,"planet","nauvis"]',
      slot_json(f2_transport_req, "steel-plate"))
    check(interim, "a transport with an empty To writes no lock", false, group_exists(f2_transport_hold))
    check(interim, "after the type change the hub keeps exactly the mod's groups", table.concat({
      f1_hold, f1_req, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
    local filter = registry_filter(probe(), platform.index, 2)
    check(interim, "the type change keeps the items", "transport/1/steel-plate/50",
      filter.kind .. "/" .. #filter.items .. "/" .. filter.items[1].name .. "/" .. filter.items[1].min)
  end},
  {id = "add", locate_at = 1010, click_at = 1030, element = function(player)
    return element(player, "shm_ol_filter_add_" .. platform.index)
  end, after = function(player)
    check(interim, "the add button lists the new filter at once", 3, filter_row_count(card(player, platform), platform.index))
    check(interim, "the add button registers an empty filter without hub sections", false, group_exists(f3_req))
    local added = registry_filter(probe(), platform.index, 3)
    check(interim, "a new filter starts with one inline block", "1/true",
      #added.blocks .. "/" .. tostring(added.blocks[1].active))
    edit_filter(player, platform.index, 1, {name = "Iron renamed"})
    check(interim, "a rename removes the groups under the old name", false, group_exists(f1_req) or group_exists(f1_hold))
    check(interim, "a rename keeps the request section in place under the new name", '["iron-plate",100,"planet","nauvis"]',
      slot_json(f1_renamed_req, "iron-plate"))
    check(interim, "a rename moves the lock section", true, group_exists(f1_renamed_hold))
    edit_filter(player, platform.index, 1, {kind = "transport"})
    check(interim, "a kind change removes the groups of the old kind", false,
      group_exists(f1_renamed_req) or group_exists(f1_renamed_hold) or group_exists(f1_req) or group_exists(f1_hold))
    check(interim, "a kind change keeps the request section in place", '["iron-plate",100,"planet","nauvis"]',
      slot_json(f1_transport_req, "iron-plate"))
    check(interim, "after the rename and kind change the hub keeps exactly the mod's groups", table.concat({
      f1_transport_req, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
    -- One item — one assignment: copper is kept by the first assignment. A
    -- pick of it for the new one goes through the production board path and
    -- is refused; the registry stays empty, and the pane of the refused
    -- assignment gets a red line (checked once its row is selected).
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, platform.index, 3, 1,
      { {name = "copper-plate", min = 50} })
    check(interim, "an item kept by another assignment is not added", "0/0",
      #registry_filter(probe(), platform.index, 3).items .. "/" .. #registry_filter(probe(), platform.index, 3).blocks[1].items)
    check(interim, "the refused pick writes no section", false, group_exists(f3_req))
  end},
  {id = "select-first", locate_at = 1100, click_at = 1120, element = function(player)
    return element(player, "shm_ol_filter_name_" .. platform.index .. "_1")
  end, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota" .. block_id
    local first, second = board_slot(row, board, 1), board_slot(row, board, 2)
    check(interim, "the first assignment's board lists the items by name", "item/copper-plate,item/iron-plate",
      (first and first.sprite or "<none>") .. "," .. (second and second.sprite or "<none>"))
    check(interim, "a selected row leaves editing on the other row", false,
      (find(row, "shm_ol_filter_kinds_" .. platform.index .. "_2") or {}).visible or false)
    local picker = find(row, "shm_ol_v2_from_" .. platform.index .. "_1__add_0")
    local slot = board_slot(row, board, 3)
    local same = picker and slot
      and picker.style.minimal_width == slot.style.minimal_width
      and picker.style.minimal_height == slot.style.minimal_height
      and picker.style.maximal_width == slot.style.maximal_width
      and picker.style.maximal_height == slot.style.maximal_height
    check(interim, "a planet slot has the size of an item slot", "same", same and "same" or "different")
    check(interim, "the items header carries no plus button", true,
      find(row, "shm_ol_v2_block_add_" .. platform.index .. "_1") == nil)
    -- The group trash is the pencil's square and sits right after it.
    local pencil = find(row, "shm_ol_v2_block_pencil" .. block_id)
    local trash = find(row, "shm_ol_v2_block_trash" .. block_id)
    local square = pencil and trash
      and pencil.style.minimal_width == trash.style.minimal_width
      and pencil.style.maximal_width == trash.style.maximal_width
    local adjacent = pencil and trash and trash.get_index_in_parent() == pencil.get_index_in_parent() + 1
    check(interim, "the group trash is the pencil's square", "same", square and "same" or "different")
    check(interim, "the group trash follows the pencil directly", true, adjacent)
    -- An empty slot offers only the items the force can get: the researched
    -- ones are listed, hidden items are not (coin and rocket-part are
    -- hidden prototypes of the game). elem_filters is the "name" condition
    -- of the game with the list of allowed names.
    local empty = board_slot(row, board, 3)
    local offered = {}
    for _, condition in ipairs(empty and empty.elem_filters or {}) do
      for _, name in ipairs(type(condition.name) == 'table' and condition.name or { condition.name }) do
        offered[name] = true
      end
    end
    check(interim, "an empty slot offers researched items and no hidden one",
      "iron-plate=true/rocket-fuel=true/coin=nil/rocket-part=nil",
      "iron-plate=" .. tostring(offered["iron-plate"] ~= nil) .. "/rocket-fuel=" .. tostring(offered["rocket-fuel"] ~= nil)
        .. "/coin=" .. tostring(offered["coin"]) .. "/rocket-part=" .. tostring(offered["rocket-part"]))
    -- A filled slot names the item, counts the stock and carries the game's
    -- own item tooltip behind the mod's hints.
    local filled = board_slot(row, board, 1)
    local tooltip_keys = {}
    local function walk(value)
      if type(value) == "table" then
        for _, child in pairs(value) do
          if type(child) == "string" then tooltip_keys[child] = true else walk(child) end
        end
      end
    end
    walk(filled and filled.tooltip)
    check(interim, "a filled slot tooltip carries the stock line, the hints and the game's item tooltip",
      "slot-counts=true/board-slot-tooltip=true/elem_tooltip=copper-plate",
      "slot-counts=" .. tostring(tooltip_keys["shm-orbital-logistics.slot-counts"] ~= nil)
        .. "/board-slot-tooltip=" .. tostring(tooltip_keys["shm-orbital-logistics.board-slot-tooltip"] ~= nil)
        .. "/elem_tooltip=" .. tostring(filled and filled.elem_tooltip and filled.elem_tooltip.name or "nil"))
    -- Two source planets through the production patch path: the native
    -- driver cannot pick a planet in the chooser.
    remote.call("shm-orbital-ui-tests", "debug_filter", player.index, platform.index,
      {id = 1, from = {fulgora = true, nauvis = true}})
  end},
  {id = "remove-fulgora", locate_at = 1190, click_at = 1210, element = function(player)
    return element(player, "shm_ol_v2_from_" .. platform.index .. "_1__fulgora")
  end, after = function(player)
    local picker = find(card(player, platform), "shm_ol_v2_from_" .. platform.index .. "_1")
    local kinds = {}
    for _, child in ipairs(picker and picker.children or {}) do kinds[#kinds + 1] = child.type end
    check(interim, "removing the first planet keeps the second one and the free slot", "sprite-button,choose-elem-button",
      table.concat(kinds, ","))
    check(interim, "the removal reaches the registry", "nauvis", registry_filter(probe(), platform.index, 1).from)
    -- The positional keys of the picker shifted: the engine pass after it
    -- must be healthy (a name collision froze the live modal once).
    local healthy = pcall(remote.call, OWNER, "on_sim_tick")
    check(interim, "the engine pass stays healthy after the shift", true, healthy)
  end},
  {id = "source-platforms", locate_at = 1280, click_at = 1300, element = function(player)
    return element(player, "shm_ol_v2_source_" .. platform.index .. "_1__2")
  end, after = function(player)
    check(interim, "the source radio switches the intake to platforms", "platforms",
      registry_filter(probe(), platform.index, 1).source)
    check(interim, "only the chosen source radio is checked", "false,true,false", source_states(player))
    -- Platform intake is carried by mod pods: the assignment has no planet
    -- request, and with an empty «To» no lock either.
    check(interim, "platform intake writes no sections for the assignment", f2_transport_req,
      table.concat(v2_groups(platform), "|"))
  end},
  {id = "source-planets", locate_at = 1370, click_at = 1390, element = function(player)
    return element(player, "shm_ol_v2_source_" .. platform.index .. "_1__1")
  end, after = function(player)
    check(interim, "the source radio switches back to planets", "planet", registry_filter(probe(), platform.index, 1).source)
    check(interim, "only the planet radio is checked again", "true,false,false", source_states(player))
  end},
  {id = "sink-platforms", locate_at = 1460, click_at = 1480, element = function(player)
    -- «Deliver to» of the transport: the planet, the platforms or either.
    return element(player, "shm_ol_v2_sink_" .. platform.index .. "_1__2")
  end, after = function(player)
    local group = find(card(player, platform), "shm_ol_v2_sink_" .. platform.index .. "_1")
    local states = {}
    for _, child in ipairs(group.children) do states[#states + 1] = tostring(child.state) end
    check(interim, "the transport gets the delivery radio: planet, platforms, either", "3/false,true,false",
      #group.children .. "/" .. table.concat(states, ","))
    check(interim, "the delivery radio switches the transport to platforms", "platforms",
      registry_filter(probe(), platform.index, 1).sink)
    -- An empty «To» carries no lock either way: the sections stay as they were.
    check(interim, "the delivery switch leaves the sections of an empty To alone", table.concat({
      f1_transport_req, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
    -- The radio sits in the To column, right under its picker: its column
    -- (the parent of the radio's section) holds the To picker, not From.
    local column = group and group.parent and group.parent.parent or nil
    check(interim, "the delivery radio sits in the To column under its picker", "true/true",
      tostring(column ~= nil and find(column, "shm_ol_v2_to_" .. platform.index .. "_1") ~= nil) .. "/"
        .. tostring(column ~= nil and find(column, "shm_ol_v2_from_" .. platform.index .. "_1") == nil))
  end},
  {id = "amount", locate_at = 1550, click_at = 1570, element = function(player)
    return element(player, "shm_ol_v2_quota" .. block_id .. "__slot_1")
  end, after = function(player)
    local window = player.gui.screen.shm_ol_amount
    check(interim, "a click on a filled slot opens the amount window", "frame", window and window.type or "<missing>")
    local item = window and find(window, "shm_ol_amount_item")
    local quality = window and find(window, "shm_ol_amount_quality")
    local field = window and find(window, "shm_ol_amount_value")
    local slider = window and find(window, "shm_ol_amount_slider")
    -- The item cell is the game's own choice of an item with a quality, the
    -- quality button the game's own quality choice.
    check(interim, "the window shows the item with its quality, its minimum and a ten-notch stack slider",
      "copper-plate|normal/quality=normal/50/1/9",
      item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality) .. "/quality=" .. tostring(quality and quality.elem_value)
        .. "/" .. field.text .. "/" .. tostring(slider.slider_value) .. "/" .. tostring(slider.get_slider_maximum())) or "<missing>")
    -- Checked at the end against the cursor point the driver recorded for
    -- the slot click: the window is 404 wide and opens one slot half plus a
    -- gap below the click — 202 to the left, 24 down.
    amount_location = window and window.location and (window.location.x .. "," .. window.location.y) or "<missing>"
  end},
  {id = "confirm", locate_at = 1640, click_at = 1660, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing")
  end, after = function(player)
    local row = card(player, platform)
    local board = "shm_ol_v2_quota" .. block_id
    check(interim, "the confirm closes the amount window", true, player.gui.screen.shm_ol_amount == nil)
    check(interim, "the confirm keeps the untouched minimum", 50, registry_filter(probe(), platform.index, 1).items[1].min)
    -- The slot drag goes through the production path: the native driver
    -- sends no mouse-down and mouse-up.
    remote.call("shm-orbital-ui-tests", "debug_board_move", player.index, platform.index, 1, 1, 1, 2)
    check(interim, "a drag swaps the two items", "item/iron-plate,item/copper-plate",
      (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
    -- The assignment takes its items from Nauvis now: the slot imports from it.
    check(interim, "the swap rewrites the hub section with the same values",
      '["iron-plate",100,"planet","nauvis"]|["copper-plate",50,"planet","nauvis"]',
      slot_json(f1_transport_req, "iron-plate") .. "|" .. slot_json(f1_transport_req, "copper-plate"))
    local filter = registry_filter(probe(), platform.index, 1)
    check(interim, "the registry keeps the swapped order and positions in the block", "iron-plate@1,copper-plate@2",
      filter.blocks[1].items[1].name .. "@" .. tostring(filter.blocks[1].items[1].pos) .. ","
        .. filter.blocks[1].items[2].name .. "@" .. tostring(filter.blocks[1].items[2].pos))
  end},
  {id = "group", locate_at = 1730, click_at = 1750, element = function(player)
    return element(player, "shm_ol_v2_block_pencil" .. block_id)
  end, after = function(player)
    local row = card(player, platform)
    local window = player.gui.screen.shm_ol_group
    local name = window and find(window, "shm_ol_group_name")
    local list = window and find(window, "shm_ol_group_list")
    check(interim, "the pencil opens the change-group window with the group unnamed", "frame/",
      window and (window.type .. "/" .. name.text) or "<missing>")
    check(interim, "the window lists the unassigned entry first", 1, list and list.selected_index or "<missing>")
    -- The focus lookup of the mod reaches the popup root: the name field is
    -- found while the window is open (the focus itself is not readable).
    check(interim, "the focus lookup finds the name field of the popup window", "textfield",
      remote.call("shm-orbital-ui-tests", "debug_find", player.index, "shm_ol_group_name"))
    -- The typed name goes through the production confirm path: the native
    -- driver cannot type.
    remote.call("shm-orbital-ui-tests", "debug_group", player.index, platform.index, 1, 1, "Iron renamed", false)
    local filter = registry_filter(probe(), platform.index, 1)
    linked_group = filter.blocks[1].group
    check(interim, "the confirm closes the change-group window", true, player.gui.screen.shm_ol_group == nil)
    check(interim, "an unknown name creates a vanilla logistic group and links the group to it", "Iron renamed", linked_group)
    check(interim, "the vanilla group carries the items on their slots", "copper-plate@2/50,iron-plate@1/100", group_items(linked_group))
    check(interim, "the vanilla group is not attached to the hub", 0, hub_group_sections(linked_group))
    check(interim, "the link leaves the mod's sections alone", table.concat({
      f1_transport_req, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
    local label = find(row, "shm_ol_v2_block_name" .. block_id)
    check(interim, "the group header names the linked group", "Iron renamed", label and label.caption or "<missing>")
  end},
  {id = "add-group", locate_at = 1820, click_at = 1840, element = function(player)
    return element(player, "shm_ol_v2_group_add_" .. platform.index .. "_1")
  end, after = function(player)
    local row = card(player, platform)
    local filter = registry_filter(probe(), platform.index, 1)
    check(interim, "Add group appends an unnamed empty group", "2/nil/0",
      #filter.blocks .. "/" .. tostring(filter.blocks[2].group) .. "/" .. #filter.blocks[2].items)
    check(interim, "the Add group button stays after adding", true,
      find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") ~= nil)
    local titles = {}
    local function collect(node)
      if not (node and node.valid) then return end
      if type(node.name) == "string" and string.match(node.name, "^shm_ol_v2_block_name_") then
        local caption = node.caption
        titles[#titles + 1] = node.name .. "=" .. (type(caption) == "table" and tostring(caption[1]) or tostring(caption))
      end
      for _, child in pairs(node.children) do collect(child) end
    end
    collect(row)
    table.sort(titles)
    check(interim, "every group is titled: the linked one by its name, the new one as unassigned",
      "shm_ol_v2_block_name_" .. platform.index .. "_1_1=Iron renamed,shm_ol_v2_block_name_" .. platform.index .. "_1_2=shm-orbital-logistics.block-unassigned",
      table.concat(titles, ","))
  end},
  {id = "off", locate_at = 1910, click_at = 1930, element = function(player)
    return element(player, "shm_ol_v2_block_active" .. block_id)
  end, after = function(player)
    local filter = registry_filter(probe(), platform.index, 1)
    check(interim, "the checkbox switches the block off in the registry", false, filter.blocks[1].active)
    check(interim, "the checkbox is unchecked", false,
      (find(card(player, platform), "shm_ol_v2_block_active" .. block_id) or {}).state)
    check(interim, "an off block requests nothing: the sections of the assignment are gone", false,
      group_exists(f1_transport_req) or group_exists(f1_transport_hold))
    check(interim, "an off block keeps the vanilla group", "copper-plate@2/50,iron-plate@1/100", group_items(linked_group))
  end},
  {id = "on", locate_at = 2000, click_at = 2020, element = function(player)
    return element(player, "shm_ol_v2_block_active" .. block_id)
  end, after = function()
    local filter = registry_filter(probe(), platform.index, 1)
    check(interim, "the checkbox switches the block back on", true, filter.blocks[1].active)
    -- An empty «To» gives the cargo everywhere but the sources: there is
    -- nothing to hold, so the assignment has no lock section.
    check(interim, "an on block requests again", true, group_exists(f1_transport_req))
    check(interim, "a transport with an empty To has no lock section", false, group_exists(f1_transport_hold))
    check(interim, "the re-enabled section lists the items in board order", '["iron-plate",100,"planet","nauvis"]',
      slot_json(f1_transport_req, "iron-plate"))
  end},
  {id = "block-trash", locate_at = 2090, click_at = 2110, element = function(player)
    return element(player, "shm_ol_v2_block_trash_" .. platform.index .. "_1_2")
  end, after = function(player)
    local row = card(player, platform)
    check(interim, "the trash removes an empty group from the assignment", 1,
      #registry_filter(probe(), platform.index, 1).blocks)
    check(interim, "the Add group button stays after the removal", true,
      find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") ~= nil)
    check(interim, "the removed group's header is gone", true,
      find(row, "shm_ol_v2_block_" .. platform.index .. "_1_2") == nil)
  end},
  {id = "select-third", locate_at = 2180, click_at = 2200, element = function(player)
    return element(player, "shm_ol_filter_name_" .. platform.index .. "_3")
  end, after = function(player)
    local notice = find(card(player, platform), "shm_ol_filter_notice")
    check(interim, "the refused pick leaves a red notice in the pane of the refused assignment",
      "label/shm-orbital-logistics.warning-rejected", notice and notice.type .. "/" .. tostring(notice.caption[2][1]) or "<missing>")
    check(interim, "the refused assignment still has no items", 0, #registry_filter(probe(), platform.index, 3).items)
  end},
  {id = "remove", locate_at = 2270, click_at = 2290, element = function(player)
    return element(player, "shm_ol_filter_trash_" .. platform.index .. "_3")
  end, after = function(player)
    check(interim, "the trash removes the assignment from the registry", 2, #probe().v2[tostring(platform.index)].filters)
    check(interim, "the trash removes its row at once", 2, filter_row_count(card(player, platform), platform.index))
    check(interim, "the trash leaves the other assignments' groups alone", table.concat({
      f1_transport_req, f2_transport_req
    }, "|"), table.concat(v2_groups(platform), "|"))
  end},
  {id = "collapse", locate_at = 2360, click_at = 2380, element = function(player)
    local row = assert(find(card(player, platform), "shm_ol_filter_name_" .. platform.index .. "_1"), "Renamed row is missing")
    renamed_caption = row.caption
    transport_status = status_key(card(player, platform))
    return assert(find(card(player, platform), "shm_ol_row_toggle"), "Production row toggle is missing")
  end},
  {id = "expand-legacy", locate_at = 2450, click_at = 2470, element = function(player)
    return assert(find(card(player, legacy), "shm_ol_row_toggle"), "Legacy row toggle is missing")
  end, after = function(player)
    local trace_value = trace(legacy)
    check(interim, "the legacy platform keeps its own service section before the first assignment", true, trace_value.own)
    check(interim, "the legacy platform keeps its resolver state before the first assignment", true, trace_value.state)
    check(interim, "the legacy platform keeps a directed depot before the first assignment", true,
      probe().depot_hubs[tostring(legacy_hub.unit_number)] ~= nil)
    check(interim, "the legacy platform lists no assignments", 0, filter_row_count(card(player, legacy), legacy.index))
    check(interim, "the legacy platform offers the add button", true,
      find(card(player, legacy), "shm_ol_filter_add_" .. legacy.index) ~= nil)
  end},
  {id = "add-first", locate_at = 2540, click_at = 2560, element = function(player)
    return assert(find(card(player, legacy), "shm_ol_filter_add_" .. legacy.index), "Production add button is missing")
  end, after = function(player)
    local state = probe()
    local trace_value = trace(legacy)
    local row = card(player, legacy)
    check(interim, "the first assignment registers on the legacy platform", 1, #(state.v2[tostring(legacy.index)].filters))
    check(interim, "the new assignment starts with the default name", "Assignment 1", registry_filter(state, legacy.index, 1).name)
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
  end},
  {id = "planet", locate_at = 2630, click_at = 2650, element = function(player)
    return assert(find(card(player, platform), "shm_ol_route_planet"), "Production route stop is missing")
  end, after = function(player)
    -- A stop of the route opens its planet in remote view; the modal stays.
    -- The controller type compares against the define: the value is a number.
    planet_view = tostring(player.controller_type == defines.controllers.remote) .. "/"
      .. (player.surface and player.surface.name or "<none>") .. "/"
      .. tostring(player.gui.screen.shm_ol_overview ~= nil)
  end},
  {id = "name", locate_at = 2720, click_at = 2740, element = function(player)
    return assert(find(card(player, legacy), "shm_ol_row_name"), "Legacy row name is missing")
  end, after = function(player)
    -- The name opens the hub and brings the view to its platform even from
    -- a remote view of a planet, left by the previous click; the modal stays
    -- and yields to the hub window. The hub is closed again for the checks
    -- of the end state.
    local on_platform = player.surface and legacy_hub.surface and player.surface.name == legacy_hub.surface.name
    hub_view = tostring(player.controller_type == defines.controllers.remote) .. "/"
      .. tostring(on_platform) .. "/"
      .. tostring(player.opened == legacy_hub) .. "/"
      .. tostring(player.gui.screen.shm_ol_overview ~= nil) .. "/"
      .. tostring(player.gui.screen.shm_ol_overview and player.gui.screen.shm_ol_overview.style.minimal_width or 0)
    player.opened = nil
    -- A pick in an empty slot goes through the production path of the board:
    -- the native driver cannot pick in the game's item chooser. The next
    -- click confirms the window that the pick opened.
    remote.call("shm-orbital-ui-tests", "debug_board_pick", player.index, legacy.index, 1, 1, "copper-plate", 1, 600, 300)
  end},
  {id = "pick-confirm", locate_at = 2810, click_at = 2830, element = function(player)
    local window = player.gui.screen.shm_ol_amount
    local slot = board_slot(card(player, legacy), "shm_ol_v2_quota_" .. legacy.index .. "_1_1", 1)
    local item = window and find(window, "shm_ol_amount_item")
    local field = window and find(window, "shm_ol_amount_value")
    -- Read before the click closes the window: the picked slot carries its
    -- item, the amount window is open on it and the slot is highlighted.
    pick_view = (slot and slot.sprite or "<missing>") .. "/"
      .. (item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality)) or "<missing>") .. "/"
      .. (field and field.text or "<missing>") .. "/" .. tostring(slot and slot.toggled)
    return assert(find(window, "shm_ol_amount_confirm"), "Amount confirm button is missing after the pick")
  end, after = function(player)
    local slot = board_slot(card(player, legacy), "shm_ol_v2_quota_" .. legacy.index .. "_1_1", 1)
    pick_closed = tostring(player.gui.screen.shm_ol_amount == nil) .. "/" .. tostring(slot and slot.toggled)
    local entry = registry_filter(probe(), legacy.index, 1).blocks[1].items[1]
    picked_view = entry and (entry.name .. "@" .. tostring(entry.pos) .. "/" .. tostring(entry.min)) or nil
    -- The assignment now takes only over Vulcanus: over Nauvis, where the
    -- platform parks, its slot is inactive — switched off like the slot of
    -- a switched-off hub section, with an invisible overlay for the clicks.
    remote.call("shm-orbital-ui-tests", "debug_filter", player.index, legacy.index, { id = 1, from = { vulcanus = true } })
  end},
  {id = "inactive-click", locate_at = 2900, click_at = 2920, element = function(player)
    -- The locator adds its invisible mark as a child of the target: the
    -- switched-off slot button takes it inside the slot, and the click lands
    -- on the overlay lying over the button.
    local row = card(player, legacy)
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    local slot = board_slot(row, board, 1)
    inactive_view = tostring(slot and slot.enabled) .. "/"
      .. tostring(find(row, board .. "__hit_1") ~= nil) .. "/"
      .. tostring(slot and slot.style.name)
    inactive_since = game.tick
    return assert(slot, "Picked slot is missing")
  end, after = function(player)
    -- The cursor moved onto the overlay before the click: the overlay must
    -- raise hover events, like a slot (the drag release relies on them).
    local overlay = "shm_ol_v2_quota_" .. legacy.index .. "_1_1__hit_1"
    local hit = false
    for _, name in ipairs(remote.call("shm-orbital-ui-tests", "debug_hovers", inactive_since)) do
      if string.sub(name, 1, #overlay) == overlay then hit = true end
    end
    inactive_click = tostring(player.gui.screen.shm_ol_amount ~= nil) .. "/" .. tostring(hit)
  end},
  {id = "inactive-confirm", locate_at = 2990, click_at = 3010, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing after the inactive click")
  end, after = function(player)
    local slot = board_slot(card(player, legacy), "shm_ol_v2_quota_" .. legacy.index .. "_1_1", 1)
    inactive_closed = tostring(player.gui.screen.shm_ol_amount == nil) .. "/" .. tostring(slot and slot.enabled) .. "/"
      .. tostring(slot and slot.toggled)
  end},
  {id = "drag", locate_at = 3080, click_at = 3100, element = function(player)
    -- The press-and-hold drag starts on the switched-off slot — through its
    -- overlay — and ends over the third slot of the same group.
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    return assert(board_slot(card(player, legacy), board, 1), "Picked slot is missing before the drag")
  end, drag_to = function(player)
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    return assert(board_slot(card(player, legacy), board, 3), "Third slot is missing before the drag")
  end, after = function(player)
    -- The item sits on the third slot, the first one is empty again, and
    -- no amount window opened: the click the game raises for the slot
    -- under the cursor after the move is swallowed.
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    local first = board_slot(card(player, legacy), board, 1)
    local third = board_slot(card(player, legacy), board, 3)
    drag_view = (third and (third.type == 'sprite-button' and third.sprite or third.type) or "<none>") .. "/"
      .. (first and (first.type == 'sprite-button' and first.sprite or first.type) or "<none>") .. "/"
      .. tostring(player.gui.screen.shm_ol_amount == nil)
    -- A filter of another quality (decision of the owner, 2026-11-29): the
    -- rare iron plate joins the block of the legacy assignment through the
    -- production path of the board; the normal iron plate is not its rival.
    local items = {}
    for _, entry in ipairs(registry_filter(probe(), legacy.index, 1).blocks[1].items) do
      items[#items + 1] = { name = entry.name, quality = entry.quality, min = entry.min, pos = entry.pos }
    end
    items[#items + 1] = { name = "iron-plate", quality = "rare", min = 150, pos = 2 }
    -- The normal plate joins too: it is another pair, and later the quality
    -- choice of the rare slot must refuse to become it.
    items[#items + 1] = { name = "iron-plate", quality = "normal", min = 10, pos = 4 }
    remote.call("shm-orbital-ui-tests", "debug_board_set", player.index, legacy.index, 1, 1, items)
  end},
  {id = "quality", locate_at = 3170, click_at = 3190, element = function(player)
    -- The slot of the rare plate: its quality mark, its tooltip and its
    -- section on the hub; the click opens the second modal of the filter.
    local row = card(player, legacy)
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    local slot = board_slot(row, board, 2)
    local entry
    for _, held in ipairs(registry_filter(probe(), legacy.index, 1).blocks[1].items) do
      if held.name == "iron-plate" and held.quality == "rare" then entry = held end
    end
    quality_view = (slot and slot.sprite or "<none>") .. "/" .. tostring(slot and slot.quality and slot.quality.name) .. "/"
      .. tostring(slot and slot.elem_tooltip and slot.elem_tooltip.name) .. "/" .. slot_counts(row, board, 2) .. "/"
      .. ((entry and (entry.name .. "|" .. tostring(entry.quality) .. "/" .. tostring(entry.min))) or "<none>") .. "/"
      .. hub_slot_quality(legacy, "req_vulcanus", "iron-plate")
    return assert(slot, "Slot of the rare plate is missing")
  end, after = function(player)
    -- The window is the second modal of the filter: the cell names the pair,
    -- the quality button shows the quality.
    local window = player.gui.screen.shm_ol_amount
    local item = window and find(window, "shm_ol_amount_item")
    local quality = window and find(window, "shm_ol_amount_quality")
    quality_window = (window and (item and item.elem_value and (item.elem_value.name .. "|" .. tostring(item.elem_value.quality)) or "<none>")
      or "<missing>") .. "/" .. tostring(quality and quality.elem_value or "<missing>")
    return assert(window and find(window, "shm_ol_amount_confirm"), "Amount confirm button is missing after the quality click")
  end},
  {id = "quality-confirm", locate_at = 3260, click_at = 3280, element = function(player)
    return assert(find(player.gui.screen.shm_ol_amount, "shm_ol_amount_confirm"), "Amount confirm button is missing")
  end, after = function(player)
    quality_closed = tostring(player.gui.screen.shm_ol_amount == nil)
    -- The quality button of the window through its production path: epic
    -- replaces rare; the normal quality is refused — the normal plate
    -- already sits on another slot of the block.
    local epic = remote.call("shm-orbital-ui-tests", "debug_board_quality", player.index, legacy.index, 1, 1, 2, "epic")
    local normal = remote.call("shm-orbital-ui-tests", "debug_board_quality", player.index, legacy.index, 1, 1, 2, "normal")
    local row = card(player, legacy)
    local board = "shm_ol_v2_quota_" .. legacy.index .. "_1_1"
    local slot = board_slot(row, board, 2)
    quality_changed = tostring(epic) .. "/" .. tostring(normal) .. "/" .. tostring(slot and slot.quality and slot.quality.name) .. "/"
      .. hub_slot_quality(legacy, "req_vulcanus", "iron-plate")
  end},
  {id = "pipette-item", locate_at = 3350, click_at = 3370, control = "pipette", element = function(player)
    -- The pipette key over a filled slot: the pair of the slot is set to go
    -- into the player's hand. The test player of a simulation holds nothing
    -- in the cursor (the game drops it in the same tick), so the hand itself
    -- is checked in the live game only; here the key path must stay healthy.
    return assert(board_slot(card(player, legacy), "shm_ol_v2_quota_" .. legacy.index .. "_1_1", 2), "Slot of the epic plate is missing")
  end},
  {id = "pipette-planet", locate_at = 3440, click_at = 3460, control = "pipette", element = function(player)
    -- The pipette key over a stop of the route of the first row (its header
    -- stays in view): the hidden item "planet icon" goes into the hand; the
    -- pickers do not change and keep their "+". The hand is emulated for the
    -- clicks that follow (adapter debug_pipette).
    return assert(find(card(player, platform), "shm_ol_route_planet"), "Route stop is missing")
  end, after = function(player)
    remote.call("shm-orbital-ui-tests", "debug_pipette", player.index, "nauvis")
    pipette_planet = remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index) .. "/"
      .. registry_filter(probe(), legacy.index, 1).from .. "/"
      .. tostring(picker_add(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1") ~= nil)
  end},
  {id = "pipette-place", locate_at = 3530, click_at = 3550, element = function(player)
    -- A left click on the "+" of the From picker under the pipette: the
    -- planet of the hand joins the places, the "+" stays.
    return assert(picker_add(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1"), "Plus of the From picker is missing")
  end, after = function(player)
    pipette_place = registry_filter(probe(), legacy.index, 1).from .. "/"
      .. remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index) .. "/"
      .. tostring(picker_add(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1") ~= nil)
  end},
  {id = "pipette-replace", locate_at = 3620, click_at = 3640, element = function(player)
    -- A click on a chosen planet under the pipette replaces it; the planet
    -- of the hand is already chosen, so the clicked one just goes away.
    return assert(find(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1__vulcanus"), "Chosen planet is missing")
  end, after = function(player)
    pipette_replace = registry_filter(probe(), legacy.index, 1).from .. "/"
      .. tostring(picker_add(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1") ~= nil)
  end},
  {id = "pipette-release", locate_at = 3710, click_at = 3730, control = "pipette", element = function(player)
    -- The pipette key not over a planet or a slot releases the pipette.
    return assert(find(card(player, legacy), "shm_ol_v2_group_add_" .. legacy.index .. "_1"), "Add group button is missing")
  end, after = function(player)
    pipette_released = remote.call("shm-orbital-ui-tests", "debug_pipette_planet", player.index)
  end},
  {id = "pipette-unknown", locate_at = 3800, click_at = 3820, element = function(player)
    -- A name that is no space location never reaches the picker (the stand
    -- has no moon: the mapping of a moon is covered by the unit test).
    remote.call("shm-orbital-ui-tests", "debug_pipette", player.index, "muluna")
    return assert(picker_add(card(player, legacy), "shm_ol_v2_from_" .. legacy.index .. "_1"), "Plus of the From picker is missing")
  end, after = function(player)
    pipette_unknown = registry_filter(probe(), legacy.index, 1).from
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
  local board = "shm_ol_v2_quota" .. block_id
  check(checks, "production mod is loaded", true, script.active_mods[OWNER] ~= nil)
  -- The mod subscribes on on_tick once: the game keeps one handler per event
  -- per mod, and a second subscription replaces the first silently. In the
  -- simulation the mod's on_tick does not tick, so the stand calls the same
  -- dispatcher; it returns the number of failed steps.
  check(checks, "the single on_tick dispatcher runs model, engine, button and focus without errors", 0,
    select(2, pcall(remote.call, OWNER, "on_game_tick")))
  check(checks, "expanded platform row belongs to the production mod", OWNER, row.get_mod())
  check(checks, "platform row is expanded by native input", true, find(row, "shm_ol_row_detail") ~= nil)
  check(checks, "rediscovery registered the seeded filters", 2, filter_row_count(row, platform.index))
  check(checks, "the first row is selected and toggled", true,
    (find(row, "shm_ol_filter_name_" .. platform.index .. "_1") or {}).toggled)
  check(checks, "no row is being edited before a click", false,
    (find(row, "shm_ol_filter_edit_" .. platform.index .. "_1") or {}).visible or false)
  check(checks, "the reserve pane shows the source group", true,
    find(row, "shm_ol_v2_source_" .. platform.index .. "_1") ~= nil)
  check(checks, "the reserve pane shows no delivery radio: only a transport delivers", true,
    find(row, "shm_ol_v2_sink_" .. platform.index .. "_1") == nil)
  local add = find(row, "shm_ol_filter_add_" .. platform.index)
  check(checks, "the add button is an icon button in the list header", "sprite-button/shm_ol_filter_header_" .. platform.index,
    add and add.type .. "/" .. add.parent.name or "<missing>")
  local source = find(row, "shm_ol_v2_source_" .. platform.index .. "_1")
  check(checks, "the source is a radio group with the planet option checked", "radiobutton/3/true,false",
    source and source.children[1].type .. "/" .. #source.children .. "/"
      .. tostring(source.children[1].state) .. "," .. tostring(source.children[2].state) or "<missing>")
  local trash = find(row, "shm_ol_filter_trash_" .. platform.index .. "_1")
  check(checks, "every filter row carries a red trash", "red_slot_button", trash and trash.style.name or "<missing>")
  check(checks, "the pane has no big remove button", true, find(row, "shm_ol_v2_remove_" .. platform.index .. "_1") == nil)
  check(checks, "the legacy giving block is gone", true, find(row, "shm_ol_now") == nil)
  check(checks, "hub providing starts from the seeded state", false, hub.providing_to_other_platforms)
  check(checks, "the iron request slot survived rediscovery with its source planet", '["iron-plate",100,"planet","nauvis"]', slot_json(f1_req, "iron-plate"))
  check(checks, "the item board shows the items and the empty rest of the row", 10, board_slot_count(row, board))
  check(checks, "the board lists the items by name", "item/copper-plate,item/iron-plate",
    (board_slot(row, board, 1) or {}).sprite .. "," .. (board_slot(row, board, 2) or {}).sprite)
  local first = find(row, board .. "__count_1")
  local second = find(row, board .. "__count_2")
  check(checks, "the minimum sits inside the first slot as a caption", "label/50",
    first and (first.type .. "/" .. first.caption) or "<missing>")
  check(checks, "the second slot shows its minimum too", "label/100",
    second and (second.type .. "/" .. second.caption) or "<missing>")
  -- The hub holds 100 normal and 100 rare iron plates: the assignment and
  -- the board count normal quality only.
  check(checks, "the slot counts the normal-quality stock only, as the assignment does", "100/0", slot_counts(row, board, 2))
  -- The alignment itself lives in the style definition (styles.lua); the
  -- stand reads the style name of the caption.
  check(checks, "the minimum is the board caption, right-aligned in the slot by its style", "label/shm_ol_board_caption",
    first and (first.type .. "/" .. first.style.name) or "<missing>")
  -- The platform is over its intake planet: copper is short with nothing
  -- on the way and goes red, iron meets its minimum and stays plain.
  check(checks, "a slot short of its minimum with nothing on the way is red", "red_slot_button", slot_style(row, board, 1))
  check(checks, "a slot with its minimum on the hub stays plain", "slot_button", slot_style(row, board, 2))
  check(checks, "the slot carries no in-transit number: the count stays in the tooltip", true,
    find(row, board .. "__transit_1") == nil and find(row, board .. "__transit_2") == nil)
  check(checks, "the board has no add-item button or per-row trash", true,
    find(row, board .. "__add_0") == nil and find(row, board .. "__remove_1") == nil)
  check(checks, "the empty slot is a picker without a minimum field", "choose-elem-button",
    (board_slot(row, board, 3) or {}).type)
  local group_name = find(row, "shm_ol_v2_block_name" .. block_id)
  check(checks, "an unnamed group is titled like a hub section", "shm-orbital-logistics.block-unassigned",
    group_name and group_name.caption[1] or "<missing>")
  local group_header = find(row, "shm_ol_v2_block" .. block_id)
  check(checks, "the group header is a checkbox, the name, a pencil and a red trash right after it",
    "checkbox,label,sprite-button,sprite-button/red_slot_button",
    group_header and (child_types(group_header) .. "/" .. group_header.children[4].style.name) or "<missing>")
  check(checks, "Add group sits under the groups", "button",
    (find(row, "shm_ol_v2_group_add_" .. platform.index .. "_1") or {}).type)
  check(checks, "no amount window is open before a click", true, player.gui.screen.shm_ol_amount == nil)
  check(checks, "the state is one status line", "shm-orbital-logistics.state-reserve-planet", status_key(row))
  -- The leg tooltip of a route arrow names both planets as text; the first
  -- arrow is the leading one of the window: from stop 13 to stop 14.
  local arrow = find(card(player, loop), "shm_ol_route_arrow")
  local tip = arrow and arrow.tooltip or nil
  check(checks, "the leg tooltip names both planets in words", "space-location-name.nauvis/ → /space-location-name.gleba",
    type(tip) == "table" and type(tip[2]) == "table" and (tostring(tip[2][1]) .. "/" .. tostring(tip[3]) .. "/" .. tostring(tip[4][1])) or "<missing>")
  -- Sixteen stops do not fit the header: a window of seven around the
  -- current stop (the first) closes over the end of the schedule, with a
  -- leading arrow for the continuation.
  local planets, arrows, toggled = {}, 0, 0
  local function collect(node)
    if not (node and node.valid) then return end
    if node.name == "shm_ol_route_planet" then
      planets[#planets + 1] = node.sprite
      if node.toggled then toggled = #planets end
    elseif node.name == "shm_ol_route_arrow" then
      arrows = arrows + 1
    end
    for _, child in pairs(node.children) do collect(child) end
  end
  collect(card(player, loop))
  check(checks, "a long loop is a window of seven stops around the current one", "7/8/4",
    #planets .. "/" .. arrows .. "/" .. toggled)
  check(checks, "the window closes over the end of the schedule: stops 14–16 and 1–4",
    "space-location/gleba,space-location/nauvis,space-location/vulcanus,space-location/nauvis,"
      .. "space-location/vulcanus,space-location/nauvis,space-location/fulgora", table.concat(planets, ","))
  return checks
end

function scenario.checks(player, observed)
  local checks = {}
  for _, value in ipairs(interim) do checks[#checks + 1] = value end
  -- A checkbox may or may not raise on_gui_click on this build: its clicks
  -- are left out of the order check and verified by state above. A click
  -- that removes its own element (the first planet, the group trash, the
  -- amount confirm) is gone before the observer reads it.
  local names, owned, checkbox_clicks = {}, true, 0
  for _, event in ipairs(observed) do
    owned = owned and event.owner == OWNER
    if event.name == "shm_ol_v2_block_active" .. block_id then
      checkbox_clicks = checkbox_clicks + 1
    elseif event.name ~= "shm_ol_v2_quota_" .. legacy.index .. "_1_1__hit_2" then
      -- The click on the second overlay (the quality step) opens the amount
      -- window; whether the observer sees the overlay before the window's
      -- refresh varies, so it is verified by the window state only.
      names[#names + 1] = event.name
    end
  end
  check(checks, "all native clicks hit real production targets in order", table.concat({
    "shm_ol_overview_button", "shm_ol_row_toggle",
    "shm_ol_filter_name_" .. platform.index .. "_2",
    "shm_ol_v2_supply_" .. platform.index .. "_2__2",
    "shm_ol_v2_proxy_" .. platform.index .. "_2",
    "shm_ol_filter_pencil_" .. platform.index .. "_2",
    "shm_ol_filter_kind_" .. platform.index .. "_2",
    "shm_ol_filter_pick_" .. platform.index .. "_2_transport",
    "shm_ol_filter_add_" .. platform.index,
    "shm_ol_filter_name_" .. platform.index .. "_1",
    "shm_ol_v2_source_" .. platform.index .. "_1__2",
    "shm_ol_v2_source_" .. platform.index .. "_1__1",
    "shm_ol_v2_sink_" .. platform.index .. "_1__2",
    "shm_ol_v2_quota" .. block_id .. "__slot_1",
    "shm_ol_v2_block_pencil" .. block_id,
    "shm_ol_v2_group_add_" .. platform.index .. "_1",
    "shm_ol_filter_name_" .. platform.index .. "_3",
    "shm_ol_row_toggle", "shm_ol_row_toggle",
    "shm_ol_filter_add_" .. legacy.index, "shm_ol_route_planet", "shm_ol_row_name",
    -- The click on the inactive slot is raised by its overlay.
    "shm_ol_v2_quota_" .. legacy.index .. "_1_1__hit_1"
  }, ","), table.concat(names, ","))
  check(checks, "all on_gui_click events belong to the production mod", true, owned)
  check(checks, "a click on a route stop opens the planet in remote view and keeps the modal",
    "true/nauvis/true", planet_view or "<missing>")
  -- SHIFT_WIDTH of src/gui/engine.lua: the modal narrows while a hub is open.
  check(checks, "a click on a platform name opens its hub, brings the view to the platform and keeps the modal",
    "true/true/true/true/560", hub_view or "<missing>")
  check(checks, "a pick in an empty slot adds the item with zero and opens its amount window on the highlighted slot",
    "item/copper-plate/copper-plate|normal/0/true", pick_view or "<missing>")
  check(checks, "confirming the picked slot closes the window and clears its highlight", "true/false", pick_closed or "<missing>")
  -- Read right after the pick, before the drag moves the item to the third slot.
  check(checks, "the picked item is registered on its slot with the minimum zero", "copper-plate@1/0",
    picked_view or "<missing>")
  check(checks, "a slot where the assignment cannot take the item is switched off with a click overlay in the plain style",
    "false/true/slot_button", inactive_view or "<missing>")
  check(checks, "a click on an inactive slot opens its amount window and the overlay raises hover",
    "true/true", inactive_click or "<missing>")
  check(checks, "confirming closes the window; the inactive slot stays switched off without highlight",
    "true/false/false", inactive_closed or "<missing>")
  check(checks, "a press-and-hold drag moves the item to the third slot and opens no amount window",
    "item/copper-plate/choose-elem-button/true", drag_view or "<missing>")
  check(checks, "a filter of another quality: the slot carries the quality mark, counts that quality, the registry and the hub hold the pair",
    "item/iron-plate/rare/iron-plate/0/0/iron-plate|rare/150/normal/10,rare/150", quality_view or "<missing>")
  check(checks, "the second modal of the filter names the pair and shows the quality choice",
    "iron-plate|rare/rare", quality_window or "<missing>")
  check(checks, "confirming closes the second modal", "true", quality_closed or "<missing>")
  check(checks, "the quality choice writes another quality and refuses the quality held on another slot",
    "true/false/epic/epic/150,normal/10", quality_changed or "<missing>")
  check(checks, "the pipette key over a route stop puts the planet icon into the hand; the picker keeps its places and its plus",
    "nauvis/vulcanus/true", pipette_planet or "<missing>")
  check(checks, "a left click on the plus under the planet pipette adds the planet and keeps the hand and the plus",
    "nauvis,vulcanus/nauvis/true", pipette_place or "<missing>")
  check(checks, "a click on a chosen planet under the planet pipette replaces it", "nauvis/true", pipette_replace or "<missing>")
  check(checks, "the pipette key away from the planets releases the hand", "", pipette_released or "<missing>")
  check(checks, "a name that is no space location never reaches the picker", "nauvis", pipette_unknown or "<missing>")
  check(checks, "the hub providing flag stays off with the proxy on", false, hub.providing_to_other_platforms)
  check(checks, "the renamed filter is listed under its new name", "Iron renamed", renamed_caption or "<missing>")
  check(checks, "the transport status names the source planet the platform orbits",
    "shm-orbital-logistics.state-transport-source", transport_status or "<missing>")
  -- The amount window is 404 wide and opens one slot half plus a gap below
  -- the click: 202 to the left, 24 down.
  local slot_click
  for _, event in ipairs(observed) do
    if not slot_click and event.name == "shm_ol_v2_quota" .. block_id .. "__slot_1" then slot_click = event end
  end
  check(checks, "the amount window opened right under the clicked slot",
    slot_click and slot_click.cursor and ((slot_click.cursor.x - 202) .. "," .. (slot_click.cursor.y + 24)) or "<no cursor>",
    amount_location or "<missing>")
  check(checks, "the linked vanilla group stays in the force without hub sections", "0/2",
    hub_group_sections(linked_group) .. "/" .. group_filter_count(linked_group))
  local state = probe()
  check(checks, "the registry ends with the two seeded filters", 2, #state.v2[tostring(platform.index)].filters)
  check(checks, "the legacy platform ends with one filter", 1, #state.v2[tostring(legacy.index)].filters)
  return checks
end

return scenario
