-- Направленный склад — одна сущность крупным блоком. Политика (чистая,
-- покрыта юнит-тестами): направление и proxy принадлежат целому блоку,
-- item/quality — только ключ общего физического инвентаря; конфликт,
-- пересечение с чужими запросами и защита доноров считаются по снимку.
-- Исполнение (игровое): владение исходными секциями, private mirrors,
-- настоящие капсулы и очистка. Оригинальные фильтры не переписываются:
-- локальное active принадлежит сущности до снятия направления.

local tags = require('prototypes.tags')
local item = require('prototypes.item')
local filters = require('prototypes.filters')

local depot = {}

depot.PREFIX = '⚙ Orbital Logistics — depot #'
local MAX_PODS = 24

local function name_of(value)
  return type(value) == 'string' and value or value and value.name
end

-- === Политика (чистая) ===

function depot.amount(value, multiplier)
  return math.floor((value or 0) * (multiplier or 1) + 0.5)
end

function depot.missing(target, on_hand, incoming)
  return math.max(0, (target or 0) - (on_hand or 0) - (incoming or 0))
end

function depot.matches(filter, name, quality, levels)
  local filter_name, wanted = item.split(filter.key)
  if filter_name ~= name then return false end
  if not wanted then return true end
  local comparator = filter.comparator or '='
  if comparator == '=' then return wanted == quality end
  local a, b = levels[quality], levels[wanted]
  if a == nil or b == nil then return false end
  if comparator == '>' then return a > b end
  if comparator == '<' then return a < b end
  if comparator == '≥' or comparator == '>=' then return a >= b end
  if comparator == '≤' or comparator == '<=' then return a <= b end
  if comparator == '≠' or comparator == '!=' then return a ~= b end
  return false
end

function depot.keys(filter, levels)
  local result = {}
  local name = item.split(filter.key)
  for quality in pairs(levels) do
    if depot.matches(filter, name, quality, levels) then
      result[#result + 1] = item.key(name, quality)
    end
  end
  table.sort(result)
  return result
end

function depot.build(sections, location, levels)
  local policies, conflicts, foreign = {}, {}, {}
  for _, section in ipairs(sections) do
    local tag = section.tag
    if section.active and tag and tag.kind == 'depot' and tag.direction then
      for _, filter in ipairs(section.filters) do
        local keys = depot.keys(filter, levels)
        for _, key in ipairs(keys) do
          local p = policies[key]
          if not p then
            p = { direction = tag.direction, proxy = tag.proxy == true, target = 0,
              protected = 0, working = false }
            policies[key] = p
          elseif p.direction ~= tag.direction or p.proxy ~= (tag.proxy == true) then
            conflicts[key] = 'incompatible-policy'
          end
          -- Positive native requests are exact quality. Keep range/max
          -- semantics in the original native predicate, not per-quality caps.
          if #keys > 1 and (filter.min or 0) > 0 then
            conflicts[key] = 'unsupported-filter'
          end
          local amount = depot.amount(filter.min, section.multiplier)
          p.target = p.target + amount
          if tags.depot_active_at(tag, location) then
            p.working = true
          else
            p.protected = p.protected + amount
          end
        end
      end
    end
  end
  for _, section in ipairs(sections) do
    local tag = section.tag
    if section.active and not (tag and tag.kind == 'depot' and tag.direction) then
      for _, filter in ipairs(section.filters) do
        for _, key in ipairs(depot.keys(filter, levels)) do
          if policies[key] then
            conflicts[key], foreign[key] = 'overlapping-request', true
          end
        end
      end
    end
  end
  for key, p in pairs(policies) do
    p.conflict = conflicts[key]
    -- A new all0 must not widen an unrelated active quantitative request.
    p.guard = not foreign[key]
  end
  return policies, conflicts
end

-- Доступный остаток донора. Свой запас и груз вне назначения защищены
-- количественно; склад не снабжает другой склад тем же предметом.
function depot.provider_available(sections, location, name, quality, stock, levels)
  local protected, blocked = 0, false
  for _, section in ipairs(sections) do
    if section.active then
      for _, filter in ipairs(section.filters) do
        if depot.matches(filter, name, quality, levels) then
          local tag = section.tag
          if tag and tag.kind == 'depot' then return 0 end
          if tag and (tag.kind == 'reserve' or (tag.kind == 'cargo' and not tags.cargo_open_at(tag, location))) then
            protected = protected + depot.amount(filter.min, section.multiplier)
          elseif not (tag and tag.kind == 'cargo' and tag.dests) then
            local from = filter.request_from or 'planet'
            if from == 'platforms' or from == 'all' then blocked = true end
          end
        end
      end
    end
  end
  return blocked and 0 or math.max(0, stock - protected)
end

function depot.cargo_available(sections, location, name, quality, levels)
  for _, section in ipairs(sections) do
    if section.active then
      for _, filter in ipairs(section.filters) do
        if depot.matches(filter, name, quality, levels) then
          local tag = section.tag
          if tag and tag.kind == 'cargo' and tag.dests and tags.cargo_open_at(tag, location) then return true end
          if not tag and filter.import_from and filter.import_from ~= location
            and (filter.request_from == nil or filter.request_from == 'planet') then return true end
        end
      end
    end
  end
  return false
end

function depot.has_depot(sections, name, quality, levels)
  for _, section in ipairs(sections) do
    if section.active and section.tag and section.tag.kind == 'depot' then
      for _, filter in ipairs(section.filters) do
        if depot.matches(filter, name, quality, levels) then return true end
      end
    end
  end
  return false
end

-- === Исполнение (игровое) ===

function depot.is_service(group)
  return group and string.sub(group, 1, #depot.PREFIX) == depot.PREFIX
end

local function states()
  storage.depot_hubs = storage.depot_hubs or {}
  return storage.depot_hubs
end

function depot.owned(section)
  local hub = section.owner
  local state = hub and storage.depot_hubs and storage.depot_hubs[hub.unit_number]
  for _, entry in ipairs(state and state.entries or {}) do
    if entry.section == section and section.valid then return true end
  end
  return false
end

function depot.conflicts(hub)
  local state = storage.depot_hubs and storage.depot_hubs[hub.unit_number]
  return state and state.conflicts or {}
end

local function remove_section(hub, section)
  if not (hub.valid and section and section.valid) then return end
  local group = section.group
  -- Reassigning a private section to a player's group relinquishes ownership.
  -- Never delete that section or mutate its newly shared filters.
  if not depot.is_service(group) then return end
  hub.get_logistic_sections().remove_section(section.index)
  local value = hub.force.get_logistic_group(group)
  if value and #value.members == 0 then hub.force.delete_logistic_group(group) end
end

local function signature(filters, multiplier)
  local parts = { tostring(multiplier or 1) }
  local indices = {}
  for index in pairs(filters) do indices[#indices + 1] = index end
  table.sort(indices)
  for _, index in ipairs(indices) do
    local filter = filters[index]
    local value = filter.value
    if value and value.name then
      parts[#parts + 1] = table.concat({
        index, value.name, name_of(value.quality) or '*',
        value.comparator or '=', filter.min or 0, tostring(filter.max),
        filter.minimum_delivery_count or 0, filter.request_from or 'planet',
        name_of(filter.import_from) or ''
      }, '/')
    end
  end
  return table.concat(parts, ';')
end

local function write_section(hub, section, group, filters, multiplier)
  if section and section.valid and section.group ~= group then section = nil end
  if not (section and section.valid) then
    section = hub.get_logistic_sections().add_section(group)
    if not section then return nil end
  end
  section.active = true
  if signature(section.filters, section.multiplier) ~= signature(filters, multiplier) then
    for index in pairs(section.filters) do section.clear_slot(index) end
    for index, filter in pairs(filters) do section.set_slot(index, filter) end
    section.multiplier = multiplier or 1
  end
  return section
end

local function quality_levels()
  local result = {}
  for name, quality in pairs(prototypes.quality) do result[name] = quality.level end
  return result
end

local function ordered_keys(map)
  local result = {}
  for key in pairs(map) do result[#result + 1] = key end
  table.sort(result)
  return result
end

local function raw_filter(filter, location, quantitative)
  local name, quality = item.split(filter.key)
  return {
    value = { type = 'item', name = name, quality = quality, comparator = filter.comparator or (quality and '=' or nil) },
    min = quantitative and filter.min or 0, max = filter.max, minimum_delivery_count = filter.minimum_delivery_count,
    request_from = 'all', import_from = quantitative and location or nil
  }
end

local function restore(state)
  for _, entry in ipairs(state.entries) do
    if entry.section.valid then entry.section.active = true end
    remove_section(state.hub, entry.mirror)
  end
  for _, section in ipairs(state.guards or {}) do remove_section(state.hub, section) end
end

--- Перехват хаба схемой v2: направленное состояние легаси снимается —
--- исходные секции возвращаются в ванильное состояние, mirrors удаляются.
--- Вызывается контроллером, когда хаб переходит под реестр фильтров.
function depot.drop_legacy_state(hub)
  local state = hub.valid and storage.depot_hubs and storage.depot_hubs[hub.unit_number]
  if not state then
    return
  end
  restore(state)
  storage.depot_hubs[hub.unit_number] = nil
end

-- Prepare precedes the legacy resolver: retagging must restore active before
-- that resolver protects a newly selected reserve/cargo role. `snapshot` is
-- the hub snapshot entity (prototypes.snapshot.of_hub), injected by the caller
-- to keep this entity free of snapshot wiring.
function depot.prepare(platforms, snapshot)
  local levels, contexts, alive = quality_levels(), {}, {}
  local had_state, seen_service = next(states()) ~= nil, false
  for _, platform in ipairs(platforms) do
    local hub = platform.hub
    alive[hub.unit_number] = true
    local state = states()[hub.unit_number]
    if state then
      for index = #state.entries, 1, -1 do
        local entry = state.entries[index]
        local section = entry.section
        local tag = section.valid and tags.parse(section.group)
        if not (tag and tag.kind == 'depot' and tag.direction) then
          if section.valid then section.active = true end
          remove_section(hub, entry.mirror)
          table.remove(state.entries, index)
        end
      end
    end
    if filters.managed(platform) then
      -- Хаб под фильтрами v2: направленное состояние поддерживается спящим
      -- (без новых захватов, снимков и контекстов) — переходный режим
      -- смешанного хаба, решение по умолчанию раунда v2.
      had_state = had_state or state ~= nil
      seen_service = seen_service or state ~= nil
    else
      local found = {}
      for _, section in pairs(hub.get_logistic_sections().sections) do
        if depot.is_service(section.group) then seen_service = true end
        if section.is_manual and not depot.is_service(section.group) then
          local tag = tags.parse(section.group)
          if tag and tag.kind == 'depot' and tag.direction and (section.active or depot.owned(section)) then
            found[#found + 1] = section
          end
        end
      end
      if #found > 0 then
        if not state then
          state = { hub = hub, entries = {}, guards = {}, next_id = 0, cursor = 0 }
          states()[hub.unit_number] = state
        end
        for _, section in ipairs(found) do
          local present = false
          for _, entry in ipairs(state.entries) do if entry.section == section then present = true end end
          if not present then
            state.next_id = state.next_id + 1
            state.entries[#state.entries + 1] = { section = section, id = state.next_id }
          end
        end
        local snap = snapshot(hub, true)
        local policies, conflicts = depot.build(snap.sections, snap.location, levels)
        state.conflicts = conflicts
        -- One private mirror per whole block retains the original slot layout,
        -- multiplier, quality predicate, max and minimum-delivery fields.
        -- Up is a quantitative all/current-orbit request (planet + permitted
        -- platform input); down/outside/conflict uses zero all/empty-orbit.
        -- Both forms also guard native outputs, without duplicating max.
        for _, guard in ipairs(state.guards) do remove_section(hub, guard) end
        state.guards = {}
        local mirrors_ok = true
        for _, entry in ipairs(state.entries) do
          local section = entry.section
          local tag = tags.parse(section.group)
          local filters = {}
          for _, saved in ipairs(snap.sections) do
            if saved.section == section then
              for _, filter in ipairs(saved.filters) do
                local keys, allowed, quantitative = depot.keys(filter, levels), true,
                  tag.direction == 'up' and tags.depot_active_at(tag, snap.location)
                for _, key in ipairs(keys) do
                  if not policies[key].guard then allowed = false end
                  if conflicts[key] then quantitative = false end
                end
                if allowed then
                  filters[filter.slot_index] = raw_filter(filter, snap.location, quantitative)
                else
                  -- A range touching a foreign request must be omitted whole,
                  -- not widened or split into independently capped qualities.
                  for _, key in ipairs(keys) do
                    policies[key].conflict, conflicts[key] = 'overlapping-request', 'overlapping-request'
                  end
                end
              end
            end
          end
          if next(filters) then
            entry.mirror = write_section(hub, entry.mirror,
              depot.PREFIX .. platform.index .. ' — control ' .. entry.id, filters, section.multiplier)
            if not entry.mirror then mirrors_ok = false end
          else
            remove_section(hub, entry.mirror)
            entry.mirror = nil
          end
          if mirrors_ok then section.active = false end
        end
        if not mirrors_ok then
          -- Do not leave an unguarded, disabled quantitative block on failure.
          restore(state)
          state.entries = {}
          for key, p in pairs(policies) do p.conflict, conflicts[key] = 'no-sections', 'no-sections' end
        end
        contexts[#contexts + 1] = { snap = snap, state = state, policies = policies, levels = levels }
      elseif state then
        restore(state)
        states()[hub.unit_number] = nil
      end
    end
  end
  if #contexts == 0 and not had_state and not seen_service then
    return { contexts = {}, peers = {}, levels = levels }
  end
  for id in pairs(states()) do if not alive[id] then states()[id] = nil end end
  local owned = {}
  for _, state in pairs(states()) do
    for _, section in ipairs(state.guards) do
      if section.valid then owned[state.hub.unit_number .. '/' .. section.index] = true end
    end
    for _, entry in ipairs(state.entries) do
      if entry.mirror and entry.mirror.valid then owned[state.hub.unit_number .. '/' .. entry.mirror.index] = true end
    end
  end
  for _, platform in ipairs(platforms) do
    local sections = platform.hub.get_logistic_sections()
    for index = sections.sections_count, 1, -1 do
      local section = sections.get_section(index)
      if section.is_manual and depot.is_service(section.group)
        and not owned[platform.hub.unit_number .. '/' .. section.index] then remove_section(platform.hub, section) end
    end
  end
  for _, force in pairs(game.forces) do
    for _, group in pairs(force.get_logistic_groups()) do
      local value = depot.is_service(group) and force.get_logistic_group(group)
      if value and #value.members == 0 then force.delete_logistic_group(group) end
    end
  end
  -- Ordinary neighbours are read only on orbits with directed depots.
  local peers = {}
  for _, platform in ipairs(platforms) do
    for _, context in ipairs(contexts) do
      if platform.force == context.snap.hub.force and platform.space_location
        and platform.space_location.name == context.snap.location then
        peers[#peers + 1] = snapshot(platform.hub, true)
        break
      end
    end
  end
  table.sort(peers, function(a, b) return a.platform.index < b.platform.index end)
  return { contexts = contexts, peers = peers, levels = levels }
end

local function inventory(entity)
  if not (entity and entity.valid) then return nil end
  return entity.get_inventory(entity.type == 'cargo-landing-pad'
    and defines.inventory.cargo_landing_pad_main or defines.inventory.hub_main)
end

local function point(entity)
  if not (entity and entity.valid) then return nil end
  return entity.get_logistic_point(entity.type == 'cargo-landing-pad'
    and defines.logistic_member_index.cargo_landing_pad_requester or defines.logistic_member_index.space_platform_hub_requester)
end

local function incoming(entity, name, quality)
  local result = 0
  local requester = point(entity)
  for _, stack in pairs(requester and requester.targeted_items_deliver or {}) do
    if stack.name == name and name_of(stack.quality) == quality then result = result + stack.count end
  end
  return result
end

local function count(entity, name, quality)
  local inv = inventory(entity)
  return inv and inv.get_item_count{name = name, quality = quality} or 0
end

-- Reserve common empty slots for every incoming item, not just the item of
-- this dispatch. Native get_insertable_count alone does not reserve space.
local function capacity(entity, name, quality)
  local inv = inventory(entity)
  if not inv then return 0 end
  local partial, pending = {}, {}
  for index = 1, #inv do
    local stack = inv[index]
    if stack.valid_for_read then
      local key = item.key(stack.name, stack.quality.name)
      partial[key] = (partial[key] or 0) + math.max(0, stack.prototype.stack_size - stack.count)
    end
  end
  local requester = point(entity)
  for _, stack in pairs(requester and requester.targeted_items_deliver or {}) do
    local key = item.key(stack.name, name_of(stack.quality))
    pending[key] = (pending[key] or 0) + stack.count
  end
  local reserved = 0
  for key, amount in pairs(pending) do
    local item_name = item.split(key)
    local size = prototypes.item[item_name].stack_size
    reserved = reserved + math.ceil(math.max(0, amount - (partial[key] or 0)) / size)
  end
  local key, size = item.key(name, quality), prototypes.item[name].stack_size
  local space = math.max(0, (partial[key] or 0) - (pending[key] or 0))
    + math.max(0, inv.count_empty_stacks() - reserved) * size
  return math.min(space, inv.get_insertable_count{name = name, quality = quality})
end

local function send(source, destination, name, quality, amount, budget)
  if budget.left <= 0 or not (source.valid and destination.valid) then return 0 end
  amount = math.min(amount, count(source, name, quality), capacity(destination, name, quality))
  if amount < 1 then return 0 end
  local pod = source.create_cargo_pod()
  if not pod then return 0 end
  local cargo, origin = pod.get_inventory(defines.inventory.cargo_unit), inventory(source)
  local moved, slot = 0, 1
  for index = 1, #origin do
    local stack = origin[index]
    if stack.valid_for_read and stack.name == name and stack.quality.name == quality then
      while slot <= #cargo and moved < amount and stack.valid_for_read do
        local before = stack.count
        cargo[slot].transfer_stack(stack, amount - moved)
        local delta = before - (stack.valid_for_read and stack.count or 0)
        moved = moved + delta
        if moved >= amount then break end
        slot = slot + 1
      end
    end
    if moved >= amount or slot > #cargo then break end
  end
  if moved == 0 then pod.destroy(); return 0 end
  local ok, message = pcall(function()
    pod.cargo_pod_destination = { type = defines.cargo_destination.station, station = destination, transform_launch_products = false }
  end)
  if not ok then
    -- No compensation items: return the same physical stacks on a rejected
    -- launch. Never destroy a loaded pod.
    origin.transfer_from_inventory(cargo)
    if cargo.is_empty() then pod.destroy()
    else
      storage.depot_pending = storage.depot_pending or {}
      storage.depot_pending[#storage.depot_pending + 1] = { pod = pod, source = source }
    end
    log('Orbital Logistics: cargo destination rejected: ' .. tostring(message))
    return 0
  end
  budget.left = budget.left - 1
  return moved
end

local function settle_pending()
  for index = #(storage.depot_pending or {}), 1, -1 do
    local pending = storage.depot_pending[index]
    if pending.pod.valid and pending.source.valid and pending.pod.cargo_pod_state == 'awaiting_launch' then
      local cargo = pending.pod.get_inventory(defines.inventory.cargo_unit)
      inventory(pending.source).transfer_from_inventory(cargo)
      if cargo.is_empty() then pending.pod.destroy() end
    end
    if not pending.pod.valid then table.remove(storage.depot_pending, index) end
  end
end

local function accepts_platforms(snap, name, quality, levels)
  if depot.has_depot(snap.sections, name, quality, levels) then return false end
  for _, section in ipairs(snap.sections) do
    if section.active then
      for _, filter in ipairs(section.filters) do
        if depot.matches(filter, name, quality, levels) then
          local source = filter.request_from or 'planet'
          if (source == 'all' or source == 'platforms')
            and (not filter.import_from or filter.import_from == snap.location) then return true end
        end
      end
    end
  end
  return false
end

local function wanted(entity, name, quality, levels)
  local target, requester = 0, point(entity)
  for _, filter in pairs(requester and requester.filters or {}) do
    if filter.name then
      local normalized = { key = item.key(filter.name, filter.quality), comparator = filter.comparator }
      if depot.matches(normalized, name, quality, levels) then target = target + math.max(0, filter.count) end
    end
  end
  return depot.missing(target, count(entity, name, quality), incoming(entity, name, quality))
end

local function peers_of(context, peers)
  local result = {}
  if not context.snap.hub.valid then return result end
  for _, peer in ipairs(peers) do
    if peer.hub.valid and peer.hub ~= context.snap.hub and peer.hub.force == context.snap.hub.force and peer.location == context.snap.location then
      result[#result + 1] = peer
    end
  end
  return result
end

function depot.dispatch(prepared)
  settle_pending()
  local budget = { left = MAX_PODS }
  local contexts = prepared.contexts
  local first = #contexts > 0 and (storage.depot_cursor or 0) % #contexts or 0
  storage.depot_cursor = (storage.depot_cursor or 0) + 1
  for offset = 1, #contexts do
    local context = contexts[(first + offset - 1) % #contexts + 1]
    local hub, policies, levels = context.snap.hub, context.policies, context.levels
    local peers = peers_of(context, prepared.peers)
    local keys = ordered_keys(policies)
    local start = #keys > 0 and context.state.cursor % #keys or 0
    context.state.cursor = context.state.cursor + 1
    for offset = 1, #keys do
      local key = keys[(start + offset - 1) % #keys + 1]
      local p, name, quality = policies[key], item.split(key)
      if hub.valid and p.working and not p.conflict then
        if p.direction == 'down' then
          local need = depot.missing(p.target, count(hub, name, quality), incoming(hub, name, quality))
          for _, peer in ipairs(peers) do
            if need > 0 and peer.hub.providing_to_other_platforms then
              local available = depot.provider_available(peer.sections, peer.location, name, quality, count(peer.hub, name, quality), levels)
              local amount = math.min(need, available)
              if amount > 0 then
                need = need - send(peer.hub, hub, name, quality, amount, budget)
              end
            end
          end
        end
        local available = math.max(0, count(hub, name, quality) - p.protected)
        local cargo_here = false
        for _, peer in ipairs(peers) do
          if peer.hub.providing_to_other_platforms and depot.cargo_available(peer.sections, peer.location, name, quality, levels)
            and depot.provider_available(peer.sections, peer.location, name, quality, count(peer.hub, name, quality), levels) > 0 then cargo_here = true end
        end
        if not cargo_here then
          local platform_need = 0
          if p.proxy and hub.providing_to_other_platforms then
            for _, peer in ipairs(peers) do
              if accepts_platforms(peer, name, quality, levels) then
                local need = wanted(peer.hub, name, quality, levels)
                available = available - send(hub, peer.hub, name, quality, math.min(available, need), budget)
                platform_need = platform_need + wanted(peer.hub, name, quality, levels)
              end
            end
          end
          if p.direction == 'down' and platform_need == 0 and available > 0 then
            local planet = game.planets[context.snap.location]
            local surface = planet and planet.surface
            if surface then
              for _, pad in pairs(surface.find_entities_filtered{ name = 'cargo-landing-pad', force = hub.force }) do
                available = available - send(hub, pad, name, quality,
                  math.min(available, wanted(pad, name, quality, levels)), budget)
              end
            end
          end
        end
      end
    end
  end
end

function depot.release_all()
  settle_pending()
  for _, state in pairs(states()) do
    if state.hub.valid then restore(state) end
  end
  for _, force in pairs(game.forces) do
    for _, platform in pairs(force.platforms) do
      if platform.hub and platform.hub.valid then
        local sections = platform.hub.get_logistic_sections()
        for index = sections.sections_count, 1, -1 do
          local section = sections.get_section(index)
          if section.is_manual and depot.is_service(section.group) then remove_section(platform.hub, section) end
        end
      end
    end
    for _, group in pairs(force.get_logistic_groups()) do
      if depot.is_service(group) then force.delete_logistic_group(group) end
    end
  end
  storage.depot_hubs = {}
end

return depot
