local report = require('report')
local registry = require('registry')

require('checks.self')

local COMMAND = 'shm-probe'
local HELP = 'без аргументов — список проверок и версия; `all` — прогон всех;'
  .. ' иначе имена проверок через пробел'

local function writer_for(player)
  return function(line)
    log(line)
    if player ~= nil then
      player.print(line)
    else
      game.print(line)
    end
  end
end

local function arguments(parameter)
  local args = {}
  if parameter == nil then
    return args
  end
  for word in string.gmatch(parameter, '%S+') do
    table.insert(args, word)
  end
  return args
end

local function describe(write)
  local mods = script.active_mods
  write(report.version(
    mods[report.MOD_NAME],
    mods['base'],
    mods['space-age']
  ))
  for _, entry in ipairs(registry.list()) do
    write(report.listing(entry.name, entry.description))
  end
end

local function handle(event)
  local player = nil
  if event.player_index ~= nil then
    player = game.get_player(event.player_index)
  end

  local write = writer_for(player)
  local args = arguments(event.parameter)

  if #args == 0 then
    describe(write)
    return
  end

  registry.run(args, write)
end

commands.add_command(COMMAND, HELP, handle)

if script.active_mods['factorio-test'] then
  require('__factorio-test__/init')({ 'tests.stand' })
end
