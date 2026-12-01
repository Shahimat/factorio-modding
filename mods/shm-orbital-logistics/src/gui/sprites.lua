data:extend(require('src.gui.sprite_prototypes'))

for _, active in ipairs({ false, true }) do
  local sprite = table.deepcopy(data.raw['utility-sprites'].default.reset_white)
  sprite.type = 'sprite'
  sprite.name = active and 'shm-ol-route-loop-active' or 'shm-ol-route-loop'
  sprite.scale = 1
  sprite.tint = active and { 1, 0.65, 0.3 } or { 0.72, 0.72, 0.72 }
  data:extend({ sprite })
end
