-- The real mod is loaded separately. Its modules and handlers are not
-- required here. The modal is one window of platform rows: the header keeps
-- the toggle, name, status and the always visible route loop; expanding a
-- row reveals its detail area.
local scenario = {
  name = "orbital",
  capture = {before = 240, after = 720},
  result_at = 360
}
local platform_index
local negative
local header_position
local route_elements

local function find(root, name)
  if not (root and root.valid) then return nil end
  if root.name == name then return root end
  for _, child in pairs(root.children) do
    local found = find(child, name)
    if found then return found end
  end
end

local function window(player)
  return assert(find(player.gui.screen, "shm_ol_overview"), "Overview window is missing")
end

local function row(player)
  return assert(find(window(player), "shm_ol_row_" .. platform_index), "Platform row is missing")
end

local function toggle(player)
  return assert(find(row(player), "shm_ol_row_toggle"), "Row toggle is missing")
end

local function header_center()
  return assert(game.simulation.get_widget_position{type = "text-button", text = "UI collapse probe"}, "Platform name button is not rendered")
end

local function list_scroll(player)
  local parent = row(player).parent
  while parent and parent.type ~= "scroll-pane" do parent = parent.parent end
  return assert(parent, "Platform list scroll-pane is missing")
end

local function route_parts(player)
  local parts = {planets = {}, arrows = {}, rings = {}}
  local function walk(root)
    for _, child in ipairs(root.children) do
      if child.tags.route_stop then parts.planets[#parts.planets + 1] = child end
      if child.tags.route_leg then parts.arrows[#parts.arrows + 1] = child end
      if child.name == "shm_ol_route_planet_ring" then parts.rings[#parts.rings + 1] = child end
      walk(child)
    end
  end
  walk(assert(find(row(player), "shm_ol_route")))
  return parts
end

local function route_checks(player)
  local parts = route_parts(player)
  local sprites, styles, arrows, same = {}, {}, {}, true
  local rings, ring_sprites, sizes, centered, scaled, passive, owned = {}, true, true, true, true, true, true
  local overlay = {}
  for index, planet in ipairs(parts.planets) do
    local ring = assert(planet.parent.shm_ol_route_planet_ring, "Production planet ring is missing")
    sprites[#sprites + 1] = planet.sprite
    styles[#styles + 1] = planet.style.name
    rings[#rings + 1] = tostring(ring.visible)
    ring_sprites = ring_sprites and ring.sprite == "shm-ol-route-planet-ring"
    sizes = sizes and planet.style.minimal_width == 32 and planet.style.minimal_height == 32
      and ring.style.minimal_width == 40 and ring.style.minimal_height == 40
    centered = centered and ring.style.left_margin == -36 and ring.style.right_margin == -4
      and ring.style.top_margin == -4 and ring.style.bottom_margin == -4
      and planet.style.left_padding == 0 and planet.style.right_padding == 0
      and planet.style.top_padding == 0 and planet.style.bottom_padding == 0
      and planet.parent.style.minimal_width == 32 and planet.parent.style.minimal_height == 32
    scaled = scaled and not ring.resize_to_sprite and ring.style.stretch_image_to_widget_size
    if index == 1 then
      overlay = {ring.style.top_margin, ring.style.right_margin, ring.style.bottom_margin, ring.style.left_margin,
        planet.style.top_padding, planet.style.right_padding, planet.style.bottom_padding, planet.style.left_padding,
        planet.parent.style.minimal_width, planet.parent.style.minimal_height}
    end
    passive = passive and ring.ignored_by_interaction
    owned = owned and ring.get_mod() == "shm-orbital-logistics"
    if planet ~= route_elements.planets[index] or ring ~= route_elements.rings[index] then same = false end
  end
  for index, arrow in ipairs(parts.arrows) do
    arrows[#arrows + 1] = arrow.sprite
    if arrow ~= route_elements.arrows[index] then same = false end
  end
  return {
    {name = "complete schedule stays in record order", expected = "space-location/nauvis,space-location/vulcanus,space-location/fulgora", actual = table.concat(sprites, ",")},
    {name = "schedule includes its closing circular arrow", expected = "shm-ol-route-arrow,shm-ol-route-arrow,shm-ol-route-loop", actual = table.concat(arrows, ",")},
    {name = "only the occupied planet is highlighted", expected = "shm_ol_route_planet_active,slot_button,slot_button", actual = table.concat(styles, ",")},
    {name = "only the occupied planet shows its ring", expected = "true,false,false", actual = table.concat(rings, ",")},
    {name = "rings use the production highlight sprite", expected = true, actual = ring_sprites},
    {name = "32x32 planets have an outer 40x40 ring", expected = true, actual = sizes},
    {name = "outer rings keep the same center and slot size", expected = true, actual = centered},
    {name = "ring overlay margins and planet padding", expected = "-4,-4,-4,-36,0,0,0,0,32,32", actual = table.concat(overlay, ",")},
    {name = "ring images follow the GUI scale", expected = true, actual = scaled},
    {name = "rings do not intercept planet tooltips", expected = true, actual = passive},
    {name = "rings belong to the production mod", expected = true, actual = owned},
    {name = "native clicks and refresh preserve route elements", expected = true, actual = same}
  }
end

local function with_route_checks(checks, player)
  for _, check in ipairs(route_checks(player)) do checks[#checks + 1] = check end
  return checks
end

-- The dedicated ring profile shares the real setup/open action, not a GUI copy.
function scenario.ring_before(player, hide_ring)
  route_elements = route_parts(player)
  log('RING-DEBUG route=' .. tostring(route_elements.planets and #route_elements.planets or '?')
    .. ' rings=' .. tostring(route_elements.rings and #route_elements.rings or '?')
    .. ' arrows=' .. tostring(route_elements.arrows and #route_elements.arrows or '?'))
  local walk_names = {}
  local function dump(root, depth)
    if not (root and root.valid) or depth > 6 then return end
    walk_names[#walk_names + 1] = string.rep(' ', depth) .. root.name .. ':' .. root.type
    for _, child in ipairs(root.children) do dump(child, depth + 1) end
  end
  dump(find(row(player), 'shm_ol_route'), 0)
  log('RING-DEBUG tree:\n' .. table.concat(walk_names, '\n'))
  if hide_ring then route_elements.rings[1].visible = false end
  return route_checks(player)
end

function scenario.ring_checks(player)
  return route_checks(player)
end

-- The reactive modal repairs externally damaged native elements on its
-- regular refresh. Destroying the ring simulates old/broken GUI content;
-- the fixture never calls production renderers or handlers.
function scenario.destroy_ring(player)
  local parts = route_parts(player)
  local ring = assert(parts.rings[1], "Production planet ring is missing")
  ring.destroy()
  return ring
end

function scenario.setup(player, options)
  negative = options.negative
  local owner = remote.call("shm-orbital-ui-tests", "prepare_player", player.index)
  assert(owner == "shm-orbital-logistics", "Setup did not create the production GUI button")
  player.force.research_all_technologies()
  local platform = assert(player.force.create_space_platform{
    name = "UI collapse probe", planet = "nauvis", starter_pack = "space-platform-starter-pack"
  })
  platform.apply_starter_pack()
  platform.schedule = {current = 1, records = {
    {station = "nauvis", wait_conditions = {{type = "time", ticks = 600}}},
    {station = "vulcanus", wait_conditions = {{type = "time", ticks = 600}}},
    {station = "fulgora", wait_conditions = {{type = "time", ticks = 600}}}
  }}
  platform.paused = true
  platform_index = platform.index
  local hub = assert(platform.hub)
  hub.request_missing_construction_materials = false
  hub.providing_to_other_platforms = false
  local section = hub.get_logistic_sections().add_section("UI reserve [reserve]")
  section.set_slot(1, {
    value = {type = "item", name = "iron-plate", quality = "normal", comparator = "="},
    min = 100, request_from = "planet", import_from = "nauvis"
  })
  hub.insert{name = "iron-plate", count = 50}
  remote.call("shm-orbital-logistics", "pass")
end

scenario.actions = {
  {id = "open", locate_at = 30, click_at = 45, element = function(player)
    return assert(find(player.gui.top, "shm_ol_overview_button"), "Overview button is missing")
  end},
  {id = "expand", locate_at = 75, click_at = 90, element = function(player)
    header_position = header_center()
    route_elements = route_parts(player)
    return toggle(player)
  end},
  {id = "collapse", locate_at = 300, click_at = 330, element = function(player)
    local button = toggle(player)
    if negative then button.enabled = false end
    return button
  end}
}

function scenario.frame(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  local location = frame.location
  return {x = location.x, y = location.y, width = frame.style.minimal_width, height = frame.style.minimal_height}
end

function scenario.reference_title(player)
  local frame = assert(player.gui.screen.shm_ol_overview)
  local title = frame.children[1].children[1]
  assert(title.type == "label" and title.get_mod() == "shm-orbital-logistics", "Production title is missing")
  return {caption = title.caption, style = title.style.name}
end

function scenario.before(player)
  local item = row(player)
  local button = assert(find(player.gui.top, "shm_ol_overview_button"))
  local scroll = list_scroll(player)
  local position = header_center()
  return with_route_checks({
    {name = "overview button uses shared mod-gui frame", expected = "mod_gui_inner_frame", actual = button.parent.name},
    {name = "overview button style", expected = "shm_ol_mod_button", actual = button.style.name},
    {name = "overview button width", expected = 37, actual = button.style.minimal_width},
    {name = "overview button height", expected = 37, actual = button.style.minimal_height},
    {name = "legacy top-level button removed", expected = true, actual = player.gui.top.shm_ol_overview_button == nil},
    {name = "platform list has no activation frame", expected = "naked_scroll_pane", actual = scroll.style.name},
    {name = "platform list forbids horizontal scrolling", expected = "never", actual = scroll.horizontal_scroll_policy},
    {name = "platform list reserves its vertical gutter", expected = "auto-and-reserve-space", actual = scroll.vertical_scroll_policy},
    {name = "scroll activation does not add left padding", expected = 0, actual = scroll.style.extra_left_padding_when_activated or false},
    {name = "scroll activation does not add right padding", expected = 0, actual = scroll.style.extra_right_padding_when_activated or false},
    {name = "platform header x stays fixed on expand", expected = header_position.x, actual = position.x},
    {name = "platform header y stays fixed on expand", expected = header_position.y, actual = position.y},
    {name = "expanded row shows its detail area", expected = true, actual = find(item, "shm_ol_row_detail") ~= nil},
    {name = "expanded row belongs to the production mod", expected = "shm-orbital-logistics", actual = item.get_mod()}
  }, player)
end

function scenario.checks(player, observed)
  local item = row(player)
  local position = header_center()
  local names = {}
  local all_owned = true
  for _, event in ipairs(observed) do
    names[#names + 1] = event.name
    if event.owner ~= "shm-orbital-logistics" then all_owned = false end
  end
  return with_route_checks({
    {name = "production mod loaded", expected = true, actual = script.active_mods["shm-orbital-logistics"] ~= nil},
    {name = "production GUI owner", expected = "shm-orbital-logistics", actual = item.get_mod()},
    {name = "overview still visible", expected = true, actual = player.gui.screen.shm_ol_overview.visible},
    {name = "platform header x stays fixed on collapse", expected = header_position.x, actual = position.x},
    {name = "platform header y stays fixed on collapse", expected = header_position.y, actual = position.y},
    {name = "row collapsed", expected = false, actual = find(item, "shm_ol_row_detail") ~= nil},
    {name = "expand tooltip restored", expected = "shm-orbital-logistics.expand", actual = toggle(player).tooltip[1]},
    {name = "native GUI targets", expected = "shm_ol_overview_button,shm_ol_row_toggle,shm_ol_row_toggle", actual = table.concat(names, ",")},
    {name = "native GUI events belong to production mod", expected = true, actual = all_owned}
  }, player)
end

return scenario
