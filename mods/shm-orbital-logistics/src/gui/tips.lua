-- Содержание «Советов и подсказок»: страница мода в общем меню игры —
-- описание, картинка и значок маршрута. Данные стадии data; окно подсказок
-- рисует сама игра, мод только объявляет содержание. Открыта сразу.

local TIPS_ROUTE = 'nauvis-vulcanus'
local TIPS_ROUTE_TAG = '[img=space-connection/' .. TIPS_ROUTE .. ']'
local SPACE_CONNECTIONS = data.raw['space-connection']

data:extend({
  {
    type = 'tips-and-tricks-item-category',
    name = 'shm-orbital-logistics',
    order = 'z-[shm-orbital-logistics]',
  },
  {
    type = 'tips-and-tricks-item',
    name = 'shm-orbital-logistics',
    category = 'shm-orbital-logistics',
    order = 'a',
    is_title = true,
    starting_status = 'unlocked',
    image = '__shm-orbital-logistics__/graphics/tips-route.png',
    -- Маршрут объявляет Space Age, который загружается раньше по зависимости.
    -- Без маршрута страница остаётся без значка.
    tag = SPACE_CONNECTIONS and SPACE_CONNECTIONS[TIPS_ROUTE] and TIPS_ROUTE_TAG or nil,
  },
})
