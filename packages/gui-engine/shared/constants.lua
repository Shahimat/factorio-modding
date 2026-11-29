local SCHEMA_VERSION = 1
local TAG_NAME = "shm_gui_engine"
local REF_KIND = "gui-engine-ref"
local BIND_KIND = "gui-engine-bind"
local MAX_REFRESH_PASSES = 32
-- add() и runtime LuaGuiElement имеют разные поля (API 2.1).
local CREATION_KEYS = {
  type = true, name = true, index = true, direction = true, column_count = true,
  elem_type = true, icon_selector = true,
  minimum_value = true, maximum_value = true, value_step = true, discrete_values = true,
  chart_player_index = true,
}
local SELECTION_KEYS = {
  item = true, tile = true, entity = true, signal = true, fluid = true, recipe = true,
  decorative = true, achievement = true, equipment = true, technology = true,
  ["item-group"] = true, ["asteroid-chunk"] = true, ["space-location"] = true,
  ["item-with-quality"] = true, ["entity-with-quality"] = true,
  ["recipe-with-quality"] = true, ["equipment-with-quality"] = true,
}
local VIEW_KEYS = {key = true, children = true, component = true, props = true, on = true, style_mods = true,
  static = true, static_version = true}
local GUI_ACTIONS = {
  on_click = "on_gui_click",
  on_text_changed = "on_gui_text_changed",
  on_confirmed = "on_gui_confirmed",
  on_checked_state_changed = "on_gui_checked_state_changed",
  on_selection_state_changed = "on_gui_selection_state_changed",
  on_elem_changed = "on_gui_elem_changed",
  on_value_changed = "on_gui_value_changed",
}
local PROPERTY_DEFAULTS = {
  caption = "", text = "", tooltip = "", visible = true, enabled = true,
  state = false, toggled = false, selected_index = 0,
}
-- Свойства, чей сброс — nil (API: «nil, чтобы не показывать»).
local PROPERTY_NIL = { quality = true }

return {
  SCHEMA_VERSION = SCHEMA_VERSION,
  TAG_NAME = TAG_NAME,
  REF_KIND = REF_KIND,
  BIND_KIND = BIND_KIND,
  MAX_REFRESH_PASSES = MAX_REFRESH_PASSES,
  CREATION_KEYS = CREATION_KEYS,
  SELECTION_KEYS = SELECTION_KEYS,
  VIEW_KEYS = VIEW_KEYS,
  GUI_ACTIONS = GUI_ACTIONS,
  PROPERTY_DEFAULTS = PROPERTY_DEFAULTS,
  PROPERTY_NIL = PROPERTY_NIL,
}
