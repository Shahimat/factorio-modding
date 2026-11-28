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

-- Число минимума в слоте доски предметов: подпись без фона поверх нижней
-- части иконки, шрифтом счётчика — как число запроса в окне хаба. Крупные
-- числа сокращаются порядком (1.0k, 1.0M).
data.raw['gui-style'].default['shm_ol_board_caption'] = {
  type = 'label_style',
  parent = 'label',
  font = 'count-font',
  font_color = { 1, 1, 1 },
  horizontal_align = 'left',
  vertical_align = 'bottom',
  left_padding = 0,
  right_padding = 0,
  top_padding = 0,
  bottom_padding = 0,
}

-- Число «в пути» в правом нижнем углу слота доски: та же подпись счётчиком,
-- синим и с выравниванием вправо — как груз в пути в окне хаба.
data.raw['gui-style'].default['shm_ol_board_transit'] = {
  type = 'label_style',
  parent = 'shm_ol_board_caption',
  font_color = { 0.35, 0.65, 1 },
  horizontal_align = 'right',
}
