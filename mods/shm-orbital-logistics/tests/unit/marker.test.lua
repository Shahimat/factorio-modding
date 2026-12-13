local marker = require('prototypes.marker')

local TAG = 2 ^ 29

local function section(slots)
  return { get_slot = function(index) return slots[index] end }
end

local function numbered(signal, code)
  return { value = { type = 'virtual', name = signal, quality = 'normal' }, min = code }
end

describe('the section marker codec', function()
  it('packs the format tag, the platform index and the assignment number into one number and unpacks it back', function()
    assert_eq(marker.FORMAT, 1)
    assert_eq(marker.SLOT, 1)
    assert_eq(marker.encode(1, 1), TAG + 2 ^ 13 + 1)
    assert_eq(marker.encode(65535, 8191), TAG + 65535 * 2 ^ 13 + 8191)
    assert_true(marker.encode(65535, 8191) < 2 ^ 31)
    assert_eq(marker.decode(marker.encode(1, 1)), { platform_index = 1, id = 1 })
    assert_eq(marker.decode(marker.encode(65535, 8191)), { platform_index = 65535, id = 8191 })
    assert_eq(marker.decode(marker.encode(4321, 777)), { platform_index = 4321, id = 777 })
    assert_eq(marker.decode(marker.encode(2, 8191)), { platform_index = 2, id = 8191 })
    assert_eq(marker.decode(marker.encode(3, 1)), { platform_index = 3, id = 1 })
  end)

  it('refuses a platform index or an assignment number outside its field instead of wrapping into a neighbour', function()
    for _, pair in ipairs({ { 0, 1 }, { 65536, 1 }, { 70000, 1 }, { 1, 0 }, { 1, 8192 }, { 1, 9000 }, { -1, 1 }, { 1.5, 1 }, { 1, 2.5 } }) do
      assert_nil(marker.encode(pair[1], pair[2]))
    end
    local _, reason = marker.encode(65536, 1)
    assert_true(reason:find('platform index 65536', 1, true) ~= nil)
    _, reason = marker.encode(1, 8192)
    assert_true(reason:find('assignment number 8192', 1, true) ~= nil)
    assert_nil((marker.filter('reserve', 'hold', 65536, 1)))
    assert_nil((marker.filter('reserve', 'hold', 1, 8192)))
  end)

  it('unpacks only its own format tag, so a number of another tag or a small constant is not a marker', function()
    assert_nil(marker.decode(0))
    assert_nil(marker.decode(8193))
    assert_nil(marker.decode(12345))
    assert_nil(marker.decode(2 * TAG + 2 ^ 13 + 1))
    assert_nil(marker.decode(3 * TAG + 65535 * 2 ^ 13 + 8191))
    assert_nil(marker.decode(2 ^ 31))
    assert_nil(marker.decode(2 ^ 31 + TAG + 2 ^ 13 + 1))
    assert_eq(marker.decode(TAG + 8193), { platform_index = 1, id = 1 })
  end)

  it('unpacks only whole numbers that name a platform and an assignment', function()
    assert_nil(marker.decode(TAG))
    assert_nil(marker.decode(TAG + 2 ^ 13))
    assert_nil(marker.decode(TAG + 1))
    assert_nil(marker.decode(TAG + 2 ^ 13 + 1 + 0.5))
    assert_nil(marker.decode(-1))
    assert_nil(marker.decode('536879105'))
    assert_nil(marker.decode(nil))
    assert_nil(marker.decode(true))
  end)

  it('gives every assignment kind and role its own fixed signal of the base game', function()
    local signals = {}
    for kind, roles in pairs(marker.SIGNALS) do
      for base, signal in pairs(roles) do
        assert_nil(signals[signal])
        signals[signal] = true
        assert_eq(signal:sub(1, 6), 'signal')
        assert_eq(marker.filter(kind, base == 'hold' and 'hold' or 'req_nauvis', 1, 1).value.name, signal)
      end
    end
    assert_eq(marker.base_of('hold'), 'hold')
    local base, place = marker.base_of('req_nauvis')
    assert_eq(base, 'req')
    assert_eq(place, 'nauvis')
    assert_nil(marker.base_of('req'))
    assert_nil(marker.base_of('lock'))
  end)

  it('builds the marker slot with the normal quality the engine needs for a number', function()
    local slot = assert(marker.filter('transport', 'req_fulgora', 12, 3))
    assert_eq(slot, { value = { type = 'virtual', name = 'signal-unlock', quality = 'normal' }, min = TAG + 12 * 2 ^ 13 + 3 })
    assert_nil((marker.filter('depot', 'lock', 1, 1)))
    local _, reason = marker.filter('depot', 'lock', 1, 1)
    assert_true(reason:find('no marker signal', 1, true) ~= nil)
  end)

  it('writes no marker while one of its signals is missing from the game', function()
    local catalog = {}
    for _, roles in pairs(marker.SIGNALS) do
      for _, signal in pairs(roles) do catalog[signal] = {} end
    end
    catalog['signal-hourglass'] = nil
    prototypes = { virtual_signal = catalog }
    local kept = marker.filter('depot', 'hold', 1, 1)
    local refused, reason = marker.filter('depot', 'hold', 1, 1)
    prototypes = nil
    assert_nil(kept)
    assert_true(reason:find('missing in this game', 1, true) ~= nil)
    assert_true(marker.filter('reserve', 'hold', 1, 1) ~= nil)
  end)

  it('reads a marker from slot 1: the signal names the kind and the role, the number the platform and the assignment', function()
    assert_eq(marker.read(section({ marker.filter('reserve', 'hold', 5, 2) })),
      { kind = 'reserve', base = 'hold', platform_index = 5, id = 2 })
    assert_eq(marker.read(section({ marker.filter('depot', 'req_fulgora', 5, 2) })),
      { kind = 'depot', base = 'req', platform_index = 5, id = 2 })
    assert_nil(marker.read(section({})))
    assert_nil(marker.read(section({ numbered('signal-0', marker.encode(5, 2)) })))
    assert_nil(marker.read(section({ numbered('signal-lock', 12345) })))
    assert_nil(marker.read(section({ numbered('signal-lock', 0) })))
    assert_nil(marker.read(section({ numbered('signal-lock', 8193) })))
    assert_nil(marker.read(section({ { value = { type = 'item', name = 'iron-plate' }, min = 536879105 } })))
    assert_nil(marker.read(section({ { value = { type = 'virtual', name = 'signal-A' }, min = 5 } })))
  end)

  it('matches a section only when slot 1 carries its own marker and a request names its planet in slot 2', function()
    local function request(place)
      return { value = { type = 'item', name = 'iron-plate', quality = 'normal' }, min = 7, import_from = place }
    end
    local marked = section({ marker.filter('depot', 'req_fulgora', 5, 2), request('fulgora') })
    assert_true(marker.matches(marked, 5, 2, 'depot', 'req_fulgora'))
    assert_false(marker.matches(marked, 5, 2, 'depot', 'req_nauvis'))
    assert_false(marker.matches(marked, 5, 2, 'reserve', 'req_fulgora'))
    assert_false(marker.matches(marked, 5, 3, 'depot', 'req_fulgora'))
    assert_false(marker.matches(marked, 6, 2, 'depot', 'req_fulgora'))
    assert_false(marker.matches(marked, 5, 2, 'depot', 'hold'))
    assert_false(marker.matches(section({ marker.filter('depot', 'req_fulgora', 5, 2), request(nil) }), 5, 2, 'depot', 'req_fulgora'))
    assert_false(marker.matches(section({ marker.filter('depot', 'req_fulgora', 5, 2), request('nauvis') }), 5, 2, 'depot', 'req_fulgora'))
    assert_true(marker.matches(section({ marker.filter('depot', 'req_fulgora', 5, 2), request({ name = 'fulgora' }) }),
      5, 2, 'depot', 'req_fulgora'))
    assert_true(marker.matches(section({ marker.filter('transport', 'hold', 5, 2), request(nil) }), 5, 2, 'transport', 'hold'))
    assert_false(marker.matches(section({ request('fulgora'), marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 2, 'depot', 'req_fulgora'))
  end)

  it('tells a placed marker from a matching one: slot 1 alone places it, a request also needs its planet in slot 2', function()
    local function request(place)
      return { value = { type = 'item', name = 'iron-plate', quality = 'normal' }, min = 7, import_from = place }
    end
    local edited = section({ marker.filter('depot', 'req_fulgora', 5, 2), request('nauvis') })
    assert_true(marker.placed(edited, 5, 2, 'depot', 'req'))
    assert_false(marker.matches(edited, 5, 2, 'depot', 'req_fulgora'))
    assert_true(marker.placed(section({ marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 2, 'depot', 'req'))
    assert_true(marker.placed(section({ marker.filter('transport', 'hold', 5, 2), request(nil) }), 5, 2, 'transport', 'hold'))
    assert_false(marker.placed(section({ marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 2, 'depot', 'hold'))
    assert_false(marker.placed(section({ marker.filter('depot', 'hold', 5, 2) }), 5, 2, 'depot', 'req'))
    assert_false(marker.placed(section({ marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 3, 'depot', 'req'))
    assert_false(marker.placed(section({ marker.filter('depot', 'req_fulgora', 5, 2) }), 6, 2, 'depot', 'req'))
    assert_false(marker.placed(section({ marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 2, 'reserve', 'req'))
    assert_false(marker.placed(section({ request('fulgora'), marker.filter('depot', 'req_fulgora', 5, 2) }), 5, 2, 'depot', 'req'))
    assert_false(marker.placed(section({}), 5, 2, 'depot', 'req'))
  end)
end)

local LOCALES = { 'en', 'ru', 'de', 'es-ES', 'fr', 'ja', 'ko', 'pl', 'pt-BR', 'uk', 'zh-CN' }

local function mod_root()
  return (string.match(debug.getinfo(1, 'S').source, '^@(.*)/tests/unit/[^/]+$'))
end

describe('the tooltip of an assignment row', function()
  it('starts with the hold signal of its kind in every locale of the mod and takes the kind as its parameter', function()
    local root = mod_root()
    for _, locale in ipairs(LOCALES) do
      local file = assert(io.open(root .. '/locale/' .. locale .. '/locale.cfg', 'r'), locale)
      local text = file:read('*a')
      file:close()
      assert_eq(string.match(text, '\nassignment%-tooltip='), nil, locale .. ' keeps a tooltip without a kind')
      for kind, roles in pairs(marker.SIGNALS) do
        local line = string.match(text, '\nassignment%-tooltip%-' .. kind .. '=([^\n]*)') or ''
        local icon = '[img=virtual-signal/' .. roles.hold .. '] '
        assert_eq(string.sub(line, 1, #icon), icon, locale .. ' tooltip of ' .. kind)
        assert_eq(line:find('__1__', 1, true) ~= nil, true, locale .. ' tooltip of ' .. kind)
      end
    end
  end)
end)
