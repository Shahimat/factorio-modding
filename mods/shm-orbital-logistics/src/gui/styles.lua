-- Стили GUI: кнопка меню в общей рамке mod-gui (как у Helmod) и стиль
-- активного слота планеты маршрута.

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

-- Кольцо — увеличенный overlay-sprite вокруг иконки. Размеры и центрирование
-- задаёт renderer; у активного слота нет квадратного фона.
data.raw['gui-style'].default['shm_ol_route_planet_active'] = {
  type = 'button_style',
  parent = 'slot_button',
  default_graphical_set = { base = { type = 'none' } },
  hovered_graphical_set = { base = { type = 'none' } },
  clicked_graphical_set = { base = { type = 'none' } },
}
