local function mod_root()
  local source = debug.getinfo(1, 'S').source
  return (string.match(source, '^@(.*)/tests/unit/[^/]+$'))
end

local function read(path)
  local file = assert(io.open(path, 'r'))
  local text = file:read('*a')
  file:close()
  return text
end

local function source_of(root, module)
  local base = root .. '/' .. string.gsub(module, '%.', '/')
  for _, candidate in ipairs({ base .. '.lua', base .. '/init.lua' }) do
    local file = io.open(candidate, 'r')
    if file then
      file:close()
      return candidate
    end
  end
  return nil
end

local function gui_sources(root)
  local directory = root .. '/src/gui/'
  local loaded, queue, sources = {}, { 'control', 'data', 'settings' }, {}
  while #queue > 0 do
    local module = table.remove(queue)
    if not loaded[module] then
      loaded[module] = true
      local path = source_of(root, module)
      if path then
        if string.sub(path, 1, #directory) == directory then sources[#sources + 1] = path end
        for required in string.gmatch(read(path), "require%s*%(%s*['\"]([%w_.]+)['\"]%s*%)") do
          queue[#queue + 1] = required
        end
      end
    end
  end
  table.sort(sources)
  return sources
end

describe('nothing but planet stubs is written into the cursor', function()
  it('keeps the single set_stack of the GUI sources the mod can load on the planet-stub path of pipette.lua', function()
    local root = assert(mod_root(), 'the test file does not lie under tests/unit of the mod')
    local directory = root .. '/src/gui/'
    local sites = {}
    for _, path in ipairs(gui_sources(root)) do
      for _ in string.gmatch(read(path), 'set_stack%s*%(') do
        sites[#sites + 1] = string.sub(path, #directory + 1)
      end
    end
    assert_eq(sites, { 'modal/shared/pipette.lua' })
  end)
end)
