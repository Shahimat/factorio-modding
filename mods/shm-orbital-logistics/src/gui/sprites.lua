-- Спрайты GUI (стадия data): собственные прототипы — чистый список в
-- src/gui/sprite_prototypes.lua; круговые стрелки — копии ванильного
-- reset_white, для них нужен data.raw.

data:extend(require('src.gui.sprite_prototypes'))

-- Два спрайта круговой стрелки замыкания маршрута: последняя остановка → первая.
-- Пассивная серым; активная оранжевая, когда платформа летит по этому плечу.
-- Обе — копии ванильного reset_white, различаются только цветом.
for _, active in ipairs({ false, true }) do
  local sprite = table.deepcopy(data.raw['utility-sprites'].default.reset_white)
  sprite.type = 'sprite'
  sprite.name = active and 'shm-ol-route-loop-active' or 'shm-ol-route-loop'
  sprite.scale = 1
  sprite.tint = active and { 1, 0.65, 0.3 } or { 0.72, 0.72, 0.72 }
  data:extend({ sprite })
end
