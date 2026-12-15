local styles = data.raw['gui-style'].default
local grip_graphics = styles.draggable_space.graphical_set

styles.shm_ol_reorder_grip = {
  type = 'button_style',
  parent = 'transparent_button',
  default_graphical_set = grip_graphics,
  hovered_graphical_set = grip_graphics,
  clicked_graphical_set = grip_graphics,
}

styles.shm_ol_reorder_grip_flow = {
  type = 'vertical_flow_style', vertical_spacing = 0, vertically_stretchable = 'off',
}

styles.shm_ol_reorder_band_pair = {
  type = 'vertical_flow_style',
  vertical_spacing = 0, vertical_align = 'bottom', horizontally_stretchable = 'on', vertically_stretchable = 'off',
}

styles.shm_ol_reorder_card = {
  type = 'frame_style',
  parent = 'invisible_frame',
  graphical_set = { base = styles.inside_deep_frame.graphical_set.base },
}

styles.shm_ol_mod_button = {
  type = 'button_style',
  parent = 'button',
  horizontal_align = 'center',
  default_graphical_set = { base = { position = { 0, 0 }, corner_size = 8 } },
  hovered_graphical_set = { base = { position = { 34, 17 }, corner_size = 8 } },
  clicked_graphical_set = { base = { position = { 51, 17 }, corner_size = 8 } },
  disabled_graphical_set = { base = { position = { 386, 17 }, corner_size = 8 } },
}

styles.shm_ol_board_caption = {
  type = 'label_style',
  parent = 'label',
  font = 'count-font',
  font_color = { 1, 1, 1 },
  horizontal_align = 'right',
  vertical_align = 'bottom',
  left_padding = 0,
  right_padding = 3,
  top_padding = 0,
  bottom_padding = 0,
}
