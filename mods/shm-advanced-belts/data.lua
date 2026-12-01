local api = require('logic.api')
local defaults = require('logic.defaults')
local names = require('logic.setting-names')

local keys = {}
for i, tier in ipairs(defaults.TIERS) do
  keys[i] = tier.key
end

ShmAdvancedBelts = api.new(keys)

if settings.startup[names.FULL_STACK].value then
  data:extend({
    {
      type = 'custom-input',
      name = 'shm-advanced-belts-full-stack-toggle',
      key_sequence = 'SHIFT + M',
      action = 'lua',
    },
  })
end
