local SLOT = 1
local FORMAT = 1
local SLOT_BITS, PLATFORM_BITS, CODE_BITS = 13, 16, 31
local SLOT_SPAN, PLATFORM_SPAN, CODE_SPAN = 2 ^ SLOT_BITS, 2 ^ PLATFORM_BITS, 2 ^ CODE_BITS
local TAG_SPAN = PLATFORM_SPAN * SLOT_SPAN
local HOLD, REQUEST = 'hold', 'req'
local REQUEST_PREFIX = 'req_'
local NORMAL = 'normal'
local SIGNALS = {
  reserve = { hold = 'signal-battery-full', req = 'signal-battery-low' },
  transport = { hold = 'signal-lock', req = 'signal-unlock' },
  depot = { hold = 'signal-hourglass', req = 'signal-input' },
}

local KINDS = {}
for kind, roles in pairs(SIGNALS) do
  for base, signal in pairs(roles) do KINDS[signal] = { kind = kind, base = base } end
end

local marker = {}

marker.SLOT = SLOT
marker.FORMAT = FORMAT
marker.SIGNALS = SIGNALS
marker.PLATFORM_LIMIT, marker.ASSIGNMENT_LIMIT = PLATFORM_SPAN, SLOT_SPAN

local function whole(value)
  return type(value) == 'number' and value == value and value % 1 == 0
end

local function name_of(value)
  if type(value) == 'string' then
    return value
  end
  return value and value.name or nil
end

function marker.base_of(role)
  if role == HOLD then
    return HOLD
  end
  if type(role) == 'string' and #role > #REQUEST_PREFIX and string.sub(role, 1, #REQUEST_PREFIX) == REQUEST_PREFIX then
    return REQUEST, string.sub(role, #REQUEST_PREFIX + 1)
  end
  return nil
end

function marker.encode(platform_index, id)
  if not whole(platform_index) or platform_index < 1 or platform_index >= PLATFORM_SPAN then
    return nil, 'platform index ' .. tostring(platform_index) .. ' does not fit the section marker'
  end
  if not whole(id) or id < 1 or id >= SLOT_SPAN then
    return nil, 'assignment number ' .. tostring(id) .. ' does not fit the section marker'
  end
  return FORMAT * TAG_SPAN + platform_index * SLOT_SPAN + id
end

function marker.decode(code)
  if not whole(code) or code < 0 or code >= CODE_SPAN then
    return nil
  end
  local tag = math.floor(code / TAG_SPAN)
  if tag ~= FORMAT then
    return nil
  end
  local rest = code - tag * TAG_SPAN
  local platform_index = math.floor(rest / SLOT_SPAN)
  local id = rest - platform_index * SLOT_SPAN
  if platform_index < 1 or id < 1 then
    return nil
  end
  return { platform_index = platform_index, id = id }
end

local checked, available = 'none', nil

local function writable()
  local current = prototypes and prototypes.virtual_signal or false
  if current ~= checked then
    checked, available = current, true
    if current then
      for _, roles in pairs(SIGNALS) do
        for _, signal in pairs(roles) do
          if not current[signal] then
            available = false
          end
        end
      end
    end
  end
  return available
end

function marker.filter(kind, role, platform_index, id)
  local base = marker.base_of(role)
  local signal = base and SIGNALS[kind] and SIGNALS[kind][base]
  local code, reason = marker.encode(platform_index, id)
  if not signal then
    return nil, 'no marker signal for ' .. tostring(kind) .. ' ' .. tostring(role)
  end
  if not code then
    return nil, reason
  end
  if not writable() then
    return nil, 'the marker signals are missing in this game'
  end
  return { value = { type = 'virtual', name = signal, quality = NORMAL }, min = code }
end

function marker.read(section)
  local slot = section.get_slot(SLOT)
  local value = slot and slot.value
  if not value or value.type ~= 'virtual' then
    return nil
  end
  local signal = KINDS[value.name]
  local code = signal and marker.decode(slot.min)
  if not code then
    return nil
  end
  return { kind = signal.kind, base = signal.base, platform_index = code.platform_index, id = code.id }
end

function marker.place(section)
  local slot = section.get_slot(SLOT + 1)
  return name_of(slot and slot.import_from)
end

local function carries(section, platform_index, id, kind, base)
  local signal = base and SIGNALS[kind] and SIGNALS[kind][base]
  local slot = section.get_slot(SLOT)
  local value = slot and slot.value
  if not signal or not value or value.type ~= 'virtual' or value.name ~= signal then
    return false
  end
  return slot.min == marker.encode(platform_index, id)
end

function marker.placed(section, platform_index, id, kind, base)
  return carries(section, platform_index, id, kind, base)
end

function marker.matches(section, platform_index, id, kind, role)
  local base, place = marker.base_of(role)
  if not carries(section, platform_index, id, kind, base) then
    return false
  end
  return base == HOLD or marker.place(section) == place
end

return marker
