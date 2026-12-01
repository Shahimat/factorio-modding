local report = {}

report.MOD_NAME = 'shm-logistic-buildings-probe'
report.PREFIX = '[shm-probe]'
report.SEPARATOR = ' | '
report.EMPTY = '—'

report.OK = 'ок'
report.FAIL = 'нет'
report.SKIP = 'пропуск'
report.CRASH = 'сбой'

report.VERSION = 'версия'
report.LISTING = 'проверка'
report.TOTAL = 'итог'

report.RESULT_ORDER = { report.OK, report.FAIL, report.SKIP, report.CRASH }

local RESULT = {}
for _, status in ipairs(report.RESULT_ORDER) do
  RESULT[status] = true
end

local SERVICE = {
  [report.VERSION] = true,
  [report.LISTING] = true,
  [report.TOTAL] = true,
}

function report.is_result(status)
  return RESULT[status] == true
end

function report.is_status(status)
  return RESULT[status] == true or SERVICE[status] == true
end

local function field(value)
  local text = value == nil and '' or tostring(value)
  text = string.gsub(text, '|', '/')
  text = string.gsub(text, '%s+', ' ')
  text = string.gsub(text, '^%s*(.-)%s*$', '%1')
  return text
end

report.field = field

function report.line(status, name, note)
  local tail = field(note)
  if tail == '' then
    tail = report.EMPTY
  end
  return table.concat({
    report.PREFIX .. ' ' .. field(status),
    field(name),
    tail,
  }, report.SEPARATOR)
end

function report.version(mod_version, base_version, space_age_version)
  local note = 'игра ' .. (base_version or 'неизвестно')
  if space_age_version == nil then
    note = note .. ', space-age нет'
  else
    note = note .. ', space-age ' .. space_age_version
  end
  return report.line(
    report.VERSION,
    report.MOD_NAME .. ' ' .. (mod_version or 'неизвестно'),
    note
  )
end

function report.listing(name, description)
  return report.line(report.LISTING, name, description)
end

function report.empty_counts()
  local counts = {}
  for _, status in ipairs(report.RESULT_ORDER) do
    counts[status] = 0
  end
  return counts
end

function report.total(counts)
  local parts = {}
  local total = 0
  for _, status in ipairs(report.RESULT_ORDER) do
    local value = counts[status] or 0
    total = total + value
    table.insert(parts, status .. ' ' .. tostring(value))
  end
  return report.line(
    report.TOTAL,
    'проверок ' .. tostring(total),
    table.concat(parts, ', ') .. ' — готово'
  )
end

return report
