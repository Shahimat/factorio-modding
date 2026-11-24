-- Орбитальный след: последнее известное по хабу, нужное соседям по орбите —
-- storage.orbit[индекс платформы] = { where, offered = { [key] = true },
-- depot = bool }: где стоит, какой груз отдаёт и есть ли склад. Порция
-- видит соседей не из своей порции по этой записи — с запаздыванием
-- не больше секунды.

local orbit = {}

local function prune(map, alive)
  for key in pairs(map) do
    if not alive[key] then
      map[key] = nil
    end
  end
end

function orbit.state()
  storage.orbit = storage.orbit or {}
  return storage.orbit
end

function orbit.prune(alive)
  prune(orbit.state(), alive)
end

function orbit.reset()
  storage.orbit = nil
end

--- След одной платформы больше не нужен: хаб перехватила схема v2, и
--- устаревшая запись не должна вводить легаси-соседей в заблуждение.
function orbit.drop(index)
  if storage.orbit then
    storage.orbit[index] = nil
  end
end

--- Ключ места «сила/место»: платформы разных сил на одной орбите — не
--- соседи.
function orbit.where_of(platform, location)
  return platform.force.name .. '/' .. location
end

return orbit
