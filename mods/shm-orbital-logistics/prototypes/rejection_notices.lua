local TTL = 1800

local notices = {}

local function assignment_notices(force_name, index, create)
  local all = storage.v2_notices
  if create then
    all = all or {}
    storage.v2_notices = all
    all[force_name] = all[force_name] or {}
    all[force_name][index] = all[force_name][index] or {}
  end
  local force = all and all[force_name]
  return force and force[index]
end

local function erase(force_name, index, id, entries)
  entries[id] = nil
  if not next(entries) then
    local force = storage.v2_notices[force_name]
    force[index] = nil
    if not next(force) then storage.v2_notices[force_name] = nil end
  end
end

local function expiry_queue()
  local queue = storage.v2_notice_expiries
  if queue then return queue end
  queue = {}
  for force_name, platforms in pairs(storage.v2_notices or {}) do
    for index, entries in pairs(platforms) do
      for id, notice in pairs(entries) do
        queue[#queue + 1] = { force = force_name, platform = index, id = id, tick = notice.tick }
      end
    end
  end
  table.sort(queue, function(a, b) return a.tick < b.tick end)
  queue.first, queue.last = 1, #queue
  storage.v2_notice_expiries = queue
  return queue
end

function notices.get(platform, id)
  local entries = assignment_notices(platform.force.name, platform.index)
  local notice = entries and entries[id]
  if notice and game.tick < notice.tick + TTL then return notice end
end

function notices.set(platform, id, item_key, other_id, reason)
  local force_name, index, tick = platform.force.name, platform.index, game.tick
  local queue = expiry_queue()
  local entries = assignment_notices(force_name, index, true)
  local previous = entries[id]
  if not previous or previous.tick ~= tick then
    queue.last = queue.last + 1
    queue[queue.last] = { force = force_name, platform = index, id = id, tick = tick }
  end
  entries[id] = { item = item_key, other = other_id, tick = tick, reason = reason }
end

function notices.remove(platform, id)
  local entries = assignment_notices(platform.force.name, platform.index)
  if entries and entries[id] then erase(platform.force.name, platform.index, id, entries) end
end

function notices.expire(tick, refresh, expire_copies)
  local queue = expiry_queue()
  local event = queue[queue.first]
  if not event or event.tick + TTL > tick then return end
  local changed = {}
  repeat
    local entries = assignment_notices(event.force, event.platform)
    local notice = entries and entries[event.id]
    local expires_now = notice and notice.tick == event.tick
    if expires_now or (not notice and expire_copies) then
      changed[event.force] = changed[event.force] or {}
      local platforms = changed[event.force]
      local affected = platforms[event.platform] or { ids = {} }
      platforms[event.platform] = affected
      affected.ids[event.id] = true
      if expires_now then
        erase(event.force, event.platform, event.id, entries)
        affected.refresh = true
      end
    end
    queue[queue.first] = nil
    queue.first = queue.first + 1
    event = queue[queue.first]
  until not event or event.tick + TTL > tick
  if not event then queue.first, queue.last = 1, 0 end
  for force_name, platforms in pairs(changed) do
    for index, affected in pairs(platforms) do
      if affected.refresh then refresh(force_name, index) end
      if expire_copies then expire_copies(force_name, index, affected.ids) end
    end
  end
end

return notices
