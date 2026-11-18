-- Place selection without typing names and without listing every planet:
-- planet mods can have very many places. Multiple selection — chosen icons
-- (a click removes) and a "+" button with the game's standard chooser with
-- search. Single selection — one such button, empty means "any place". The
-- selection is kept in the container's `tags` and read on "Apply".

local picker = {}
local SIZE = require('logic.overview_layout').PLACE

local function sorted(set)
  local names = {}
  for name in pairs(set or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

local function render(grid)
  grid.clear()
  local opts = grid.tags
  if opts.single then
    local value = opts.selected[1]
    grid.add({
      type = 'choose-elem-button',
      name = grid.name .. '__choose',
      elem_type = 'space-location',
      ['space-location'] = value,
      enabled = opts.enabled,
      tooltip = opts.tooltip,
      tags = { picker_add = true },
    }).style.size = SIZE
    return
  end
  for _, name in ipairs(opts.selected) do
    local prototype = prototypes.space_location[name]
    local button = grid.add({
      type = 'sprite-button',
      name = grid.name .. '__' .. name,
      sprite = prototype and ('space-location/' .. name) or 'utility/questionmark',
      tooltip = { '', prototype and prototype.localised_name or name, '\n', { 'shm-orbital-logistics.picker-remove' } },
      enabled = opts.enabled,
      style = 'slot_sized_button',
      tags = { picker_remove = name },
    })
    button.style.size = SIZE
  end
  grid.add({
    type = 'choose-elem-button',
    name = grid.name .. '__add',
    elem_type = 'space-location',
    enabled = opts.enabled,
    tooltip = opts.tooltip,
    tags = { picker_add = true },
  }).style.size = SIZE
end

--- A place picker named `name`. `single` — at most one place.
function picker.add(parent, name, _, selected, opts)
  opts = opts or {}
  local definition = {
    type = opts.columns and 'table' or 'flow',
    name = name,
    tags = {
      picker = true,
      single = opts.single == true,
      enabled = opts.enabled ~= false,
      tooltip = opts.tooltip,
      selected = sorted(selected),
    },
  }
  if opts.columns then
    definition.column_count = opts.columns
  else
    definition.direction = 'horizontal'
  end
  local flow = parent.add(definition)
  if opts.columns then flow.style.cell_padding = 0 end
  flow.style.horizontal_spacing = 0
  render(flow)
  return flow
end

--- Selected places as a set; nil when nothing is selected.
function picker.read(flow)
  if not (flow and flow.valid and flow.tags.picker) then
    return nil
  end
  local list = flow.tags.selected
  if flow.tags.single then
    local button = flow.children[1]
    local value = button and button.elem_value
    list = value and { value } or {}
  end
  local set = nil
  for _, name in ipairs(list) do
    set = set or {}
    set[name] = true
  end
  return set
end

--- A place set as a comma-separated string — the form tags understand.
function picker.text(set)
  return table.concat(sorted(set), ',')
end

--- A comma-separated string into a set.
function picker.set(text)
  local set = nil
  for raw in string.gmatch(text or '', '[^,%s]+') do
    set = set or {}
    set[raw] = true
  end
  return set
end

local function update(flow, selected)
  local tags = flow.tags
  tags.selected = selected
  flow.tags = tags
  render(flow)
end

--- Update selected places from outside the picker (auto-applied section
--- rows): rewrites tags and re-renders.
function picker.set_selected(flow, selected)
  update(flow, selected)
end

--- Clicking a selected place removes it. Returns true when handled.
function picker.on_click(event)
  local element = event.element
  if not (element and element.valid and element.tags.picker_remove) then
    return false
  end
  local flow = element.parent
  local selected = {}
  for _, name in ipairs(flow.tags.selected) do
    if name ~= element.tags.picker_remove then
      selected[#selected + 1] = name
    end
  end
  update(flow, selected)
  return true
end

--- A place was chosen in the game window. Multi-selection — add it and
--- clear the "+" button; single — the value stays in the button itself.
function picker.on_elem_changed(event)
  local element = event.element
  if not (element and element.valid and element.tags.picker_add) then
    return false
  end
  local flow = element.parent
  if flow.tags.single then
    return true
  end
  local value = element.elem_value
  if value then
    local set = {}
    for _, name in ipairs(flow.tags.selected) do
      set[name] = true
    end
    set[value] = true
    update(flow, sorted(set))
  end
  return true
end

return picker
