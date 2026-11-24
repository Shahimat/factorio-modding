-- Стили GUI: кнопка меню в общей рамке mod-gui (как у Helmod) и поле
-- минимума доски предметов.

-- Кнопка меню в общей рамке mod-gui, как у Helmod: те же размеры и
-- ванильные графические наборы, но собственный значок и никакой зависимости.
data.raw['gui-style'].default['shm_ol_mod_button'] = {
  type = 'button_style',
  parent = 'button',
  horizontal_align = 'center',
  default_graphical_set = { base = { position = { 0, 0 }, corner_size = 8 } },
  hovered_graphical_set = { base = { position = { 34, 17 }, corner_size = 8 } },
  clicked_graphical_set = { base = { position = { 51, 17 }, corner_size = 8 } },
  disabled_graphical_set = { base = { position = { 386, 17 }, corner_size = 8 } },
}

-- Поле минимума в слоте доски предметов: без фона, поверх нижней части
-- иконки, шрифтом счётчика — как число запроса в окне хаба.
data.raw['gui-style'].default['shm_ol_board_count'] = {
  type = 'textbox_style',
  parent = 'textbox',
  font = 'count-font',
  font_color = { 1, 1, 1 },
  default_background = { type = 'none' },
  active_background = { type = 'none' },
  hover_background = { type = 'none' },
  disabled_background = { type = 'none' },
}
