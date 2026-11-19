-- Only production GUI and native mouse input. No production modules/handlers
-- are imported; empty hubs isolate UI acceptance from the transport tests.
local scenario = {
  name = "orbital-depot",
  capture = {before = 240, after = 1200},
  result_at = 900
}
local L = "shm-orbital-logistics."
local OWNER = "shm-orbital-logistics"
local LEGACY = "UI depot [depot:nauvis]"
local DOWN_PROXY = "UI depot [depot:nauvis;down;proxy]"
local DOWN = "UI depot [depot:nauvis;down]"
local PROXY_LEGACY = "UI proxy legacy [depot:nauvis]"
local PROXY_UP = "UI proxy legacy [depot:nauvis;up]"
local UNTOUCHED = "UI untouched [depot:*]"
local platform
local primary
local peer
local proxy_legacy
local untouched
local original = {}
local negative
local interim = {}
local initial_controls
local final_controls
local calibration = {}
local button_calibration = {}
local button_styles = {}

local function button_style(button)
  local style = button.style
  return helpers.table_to_json({
    style.name, style.minimal_width, style.maximal_width, style.minimal_height, style.maximal_height,
    style.left_padding, style.right_padding, style.top_padding, style.bottom_padding
  })
end

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function card(player)
  return assert(find(player.gui.screen.shm_ol_overview, "shm_ol_row_" .. platform.index), "Production platform row is missing")
end

local function section_row(player, section)
  return assert(find(card(player), "shm_ol_section_" .. platform.index .. "_" .. section.index), "Production section row is missing")
end

local function element(player, prefix, section)
  return assert(find(card(player), prefix .. platform.index .. "_" .. section.index), "Production depot control is missing: " .. prefix)
end

local function has(value, text)
  if type(value) == "string" then return string.find(value, text, 1, true) ~= nil end
  if type(value) == "table" then
    for _, part in pairs(value) do if has(part, text) then return true end end
  end
  return false
end

local function caption_has(root, text)
  if (root.type == "label" or root.type == "button" or root.type == "sprite-button") and has(root.caption, text) then return true end
  for _, child in pairs(root.children) do if caption_has(child, text) then return true end end
  return false
end

local function value_name(value)
  if type(value) == "string" then return value end
  return value and value.name or "<nil>"
end

local function atom(value)
  return value == nil and "<nil>" or value
end

local function filters(section)
  local rows = {}
  local indices = {}
  for index in pairs(section.filters) do indices[#indices + 1] = index end
  table.sort(indices)
  for _, index in ipairs(indices) do
    local filter = section.filters[index]
    local value = filter.value or {}
    rows[#rows + 1] = {
      index, atom(filter.index), atom(value.type), atom(value.name), value_name(value.quality),
      atom(value.comparator), atom(filter.min), atom(filter.max), atom(filter.minimum_delivery_count),
      atom(filter.request_from), value_name(filter.import_from)
    }
  end
  return helpers.table_to_json({multiplier = section.multiplier, slots = rows})
end

local function remember_controls(player)
  local places = element(player, "shm_ol_places_", primary)
  return {
    purpose = element(player, "shm_ol_purpose_", primary),
    places = places,
    direction = element(player, "shm_ol_depot_direction_", primary),
    proxy = element(player, "shm_ol_depot_proxy_", primary),
    selected = helpers.table_to_json(places.tags.selected)
  }
end

local function same_controls(player, previous)
  if not previous then return false end
  local current = remember_controls(player)
  for _, key in ipairs({"purpose", "places", "direction", "proxy"}) do
    if not previous[key].valid or previous[key] ~= current[key] then return false end
  end
  return previous.selected == current.selected and previous.purpose.selected_index == 4
end

local function check(list, name, expected, actual)
  list[#list + 1] = {name = name, expected = expected, actual = actual}
end

local function preserved(list, stage)
  check(list, stage .. " iron/copper filters and multiplier preserved", original.primary, filters(primary))
  check(list, stage .. " shared-group peer filters and multiplier preserved", original.peer, filters(peer))
  check(list, stage .. " legacy Proxy filters preserved", original.proxy, filters(proxy_legacy))
  check(list, stage .. " unrelated legacy group unchanged", UNTOUCHED, untouched.group)
  check(list, stage .. " unrelated legacy filters preserved", original.untouched, filters(untouched))
  check(list, stage .. " unrelated legacy section remains enabled", true, untouched.active)
end

local function managed_gui(list, player, stage, proxy)
  local row = section_row(player, primary)
  local direction = element(player, "shm_ol_depot_direction_", primary)
  local toggle = element(player, "shm_ol_depot_proxy_", primary)
  check(list, stage .. " direction is rendered as platform to generic planet", true,
    has(direction.caption, "[img=utility/side_menu_space_platforms_icon]")
      and has(direction.caption, "[img=utility/right_arrow]")
      and has(direction.caption, "[img=shm-ol-depot-planet]"))
  check(list, stage .. " Proxy caption matches the actual policy", true, has(toggle.caption, L .. (proxy and "depot-proxy-on" or "depot-proxy-off")))
  check(list, stage .. " managed original is locally off", false, primary.active)
  check(list, stage .. " managed section is not labelled player-off", false, caption_has(row, L .. "now-inactive"))
  check(list, stage .. " managed section is not labelled cargo-held", false,
    caption_has(row, L .. "now-released") or caption_has(row, L .. "section-released-mark"))
  check(list, stage .. " direction is explained in production details", true, caption_has(row, L .. "depot-down"))
  check(list, stage .. " no legacy source warning for the managed depot", true,
    find(card(player), "shm_ol_warning_depot_source") == nil and find(card(player), "shm_ol_warning_depot_drop") == nil)
end

function scenario.setup(player, options)
  assert(options.display_scale == 1, "orbital-depot currently accepts display-scale 1 only")
  negative = options.negative
  -- The locator reports MapPosition, not GUI pixels. Two zero-sized,
  -- non-interactive flows calibrate that mapping; no visible state marker.
  for index, point in ipairs(options.markers) do
    local probe = player.gui.screen.add{type = "flow", direction = "horizontal", ignored_by_interaction = true}
    probe.style.width = 0
    probe.style.height = 0
    probe.style.padding = 0
    probe.location = point
    calibration[index] = probe
  end
  -- A zero-size child of a text button is located near its content origin,
  -- not its center. Measure that offset with the same caption and style.
  -- These calibration buttons are removed before either screenshot.
  for _, name in ipairs({"direction", "proxy"}) do
    local button = player.gui.screen.add{
      type = "button", ignored_by_interaction = true,
      caption = name == "direction"
        and "[img=utility/side_menu_space_platforms_icon][img=utility/left_arrow][img=shm-ol-depot-planet]"
        or {"", "✓ ", {L .. "depot-proxy-on"}}
    }
    button.location = options.markers[1]
    button.style.width, button.style.height = 116, 32
    if name == "direction" then button.style.padding = 0 end
    button_calibration[name], button_styles[name] = button, button_style(button)
  end
  local owner = remote.call("shm-orbital-ui-tests", "prepare_player", player.index)
  assert(owner == OWNER, "Setup did not create the production overview button")
  player.force.research_all_technologies()
  local function create(name)
    local value = assert(player.force.create_space_platform{
      name = name, planet = "nauvis", starter_pack = "space-platform-starter-pack"
    })
    value.apply_starter_pack()
    value.paused = true
    local hub = assert(value.hub)
    hub.request_missing_construction_materials = false
    hub.providing_to_other_platforms = true
    hub.get_inventory(defines.inventory.hub_main).clear()
    local sections = hub.get_logistic_sections()
    for index = sections.sections_count, 1, -1 do sections.remove_section(index) end
    return value, sections
  end
  local sections
  platform, sections = create("UI depot probe")
  primary = assert(sections.add_section(LEGACY))
  primary.set_slot(2, {
    value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="},
    min = 120, max = 240, minimum_delivery_count = 10, request_from = "planet", import_from = "vulcanus"
  })
  primary.set_slot(5, {
    value = {type = "item", name = "copper-plate", quality = "uncommon", comparator = "="},
    min = 75, max = 180, minimum_delivery_count = 5, request_from = "planet", import_from = "fulgora"
  })
  primary.multiplier = 1.5
  proxy_legacy = assert(sections.add_section(PROXY_LEGACY))
  proxy_legacy.set_slot(3, {
    value = {type = "item", name = "coal", quality = "normal", comparator = "="},
    min = 30, max = 60, request_from = "planet", import_from = "vulcanus"
  })
  untouched = assert(sections.add_section(UNTOUCHED))
  untouched.set_slot(4, {
    value = {type = "item", name = "wood", quality = "normal", comparator = "="},
    min = 20, max = 40, request_from = "planet", import_from = "vulcanus"
  })
  local other, peer_sections = create("UI depot shared-group peer")
  assert(other.hub, "Shared-group peer has no hub")
  peer = assert(peer_sections.add_section(LEGACY))
  peer.multiplier = 2.25
  original = {primary = filters(primary), peer = filters(peer), proxy = filters(proxy_legacy), untouched = filters(untouched)}
  remote.call(OWNER, "pass")
end

scenario.actions = {
  -- Driver age starts at 1: click_at=0 is a locator-only preflight, cleaned
  -- at age 5. It never calls mouse_click or targets a production handler.
  {id = "depot-calibration-a", locate_at = 1, click_at = 0, element = function() return calibration[1] end},
  {id = "depot-calibration-b", locate_at = 1, click_at = 0, element = function() return calibration[2] end},
  {id = "depot-direction-anchor", locate_at = 1, click_at = 0, element = function() return button_calibration.direction end},
  {id = "depot-proxy-anchor", locate_at = 1, click_at = 0, element = function() return button_calibration.proxy end},
  {id = "open", locate_at = 30, click_at = 45, element = function(player)
    return assert(find(player.gui.top, "shm_ol_overview_button"), "Production overview button is missing")
  end, after = function()
    check(interim, "opening overview does not migrate the legacy tag", LEGACY, primary.group)
    check(interim, "opening overview does not migrate the peer", LEGACY, peer.group)
  end},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    return assert(find(card(player), "shm_ol_row_toggle"), "Production row toggle is missing")
  end},
  {id = "direction", locate_at = 300, click_at = 330, element = function(player)
    check(interim, "idle refresh preserves the legacy controls and selection", true, same_controls(player, initial_controls))
    check(interim, "idle refresh does not migrate the legacy tag", LEGACY, primary.group)
    return element(player, "shm_ol_depot_direction_", primary)
  end, after = function()
    check(interim, "first legacy direction click selects down with Proxy on", DOWN_PROXY, primary.group)
    check(interim, "direction renames every hub in the group", DOWN_PROXY, peer.group)
    check(interim, "managed shared-group peer is locally off", false, peer.active)
    preserved(interim, "after direction")
  end},
  {id = "proxy", locate_at = 420, click_at = 450, element = function(player)
    managed_gui(interim, player, "after direction refresh", true)
    local button = element(player, "shm_ol_depot_proxy_", primary)
    if negative then button.enabled = false end
    return button
  end, after = function()
    check(interim, "Proxy click keeps down and disables Proxy", DOWN, primary.group)
    check(interim, "Proxy renames every hub in the group", DOWN, peer.group)
    preserved(interim, "after Proxy")
  end},
  {id = "legacy-proxy", locate_at = 540, click_at = 570, element = function(player)
    managed_gui(interim, player, "after Proxy refresh", false)
    return element(player, "shm_ol_depot_proxy_", proxy_legacy)
  end, after = function()
    check(interim, "first legacy Proxy click selects up with Proxy off", PROXY_UP, proxy_legacy.group)
    preserved(interim, "after legacy Proxy")
  end},
  {id = "details", locate_at = 690, click_at = 720, element = function(player)
    final_controls = remember_controls(player)
    return assert(find(section_row(player, primary), "shm_ol_expand"), "Production details toggle is missing")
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
  for _, probe in ipairs(calibration) do if probe.valid then probe.destroy() end end
  for _, probe in pairs(button_calibration) do if probe.valid then probe.destroy() end end
  initial_controls = remember_controls(player)
  check(checks, "production mod is loaded", true, script.active_mods[OWNER] ~= nil)
  check(checks, "expanded platform row belongs to the production mod", OWNER, card(player).get_mod())
  check(checks, "platform row is expanded by native input", true, find(card(player), "shm_ol_row_detail") ~= nil)
  check(checks, "opening and expanding do not migrate the legacy block", LEGACY, primary.group)
  check(checks, "opening and expanding preserve the native legacy checkbox", true, primary.active)
  check(checks, "legacy direction defaults to the generic up icon", true, has(initial_controls.direction.caption, "[img=utility/left_arrow]"))
  check(checks, "legacy direction tooltip explains explicit migration", true, has(initial_controls.direction.tooltip, L .. "depot-legacy-tooltip"))
  check(checks, "legacy Proxy defaults to on", true, has(initial_controls.proxy.caption, L .. "depot-proxy-on"))
  check(checks, "legacy Proxy tooltip explains explicit migration", true, has(initial_controls.proxy.tooltip, L .. "depot-legacy-tooltip"))
  for _, name in ipairs({"direction", "proxy"}) do
    check(checks, name .. " locator calibration matches production style", button_styles[name], button_style(initial_controls[name]))
    check(checks, name .. " target belongs to the production mod", OWNER, initial_controls[name].get_mod())
    check(checks, name .. " target width", 116, initial_controls[name].style.minimal_width)
    check(checks, name .. " target height", 32, initial_controls[name].style.minimal_height)
  end
  preserved(checks, "before native settings input")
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
    "shm_ol_depot_direction_" .. platform.index .. "_" .. primary.index,
    "shm_ol_depot_proxy_" .. platform.index .. "_" .. primary.index,
    "shm_ol_depot_proxy_" .. platform.index .. "_" .. proxy_legacy.index,
    "shm_ol_expand"
  }, ","), table.concat(names, ","))
  check(checks, "all on_gui_click events belong to the production mod", true, owned)
  check(checks, "delayed idle refresh preserves final controls and selection", true, same_controls(player, final_controls))
  check(checks, "final primary tag", DOWN, primary.group)
  check(checks, "final shared-group peer tag", DOWN, peer.group)
  check(checks, "final first-click legacy Proxy policy", PROXY_UP, proxy_legacy.group)
  check(checks, "new up section is locally off under mod control", false, proxy_legacy.active)
  local up_row = section_row(player, proxy_legacy)
  check(checks, "managed up has its own honest production status", true, caption_has(up_row, L .. "depot-up"))
  check(checks, "managed up is not labelled player-off or cargo-held", false,
    caption_has(up_row, L .. "now-inactive") or caption_has(up_row, L .. "now-released"))
  check(checks, "iron remains in its original slot", "iron-plate", primary.get_slot(2).value.name)
  check(checks, "copper remains in its original slot", "copper-plate", primary.get_slot(5).value.name)
  local details = section_row(player, primary)
  check(checks, "expanded details explain mod ownership", true, caption_has(details, L .. "details-depot-controlled"))
  check(checks, "expanded details do not use the legacy depot phrase", false, caption_has(details, L .. "details-depot-here"))
  managed_gui(checks, player, "final", false)
  preserved(checks, "final")
  return checks
end

return scenario
