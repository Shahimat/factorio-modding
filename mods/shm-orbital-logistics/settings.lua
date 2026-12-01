data:extend({
  {
    type = 'bool-setting',
    name = 'shm-orbital-logistics-enabled',
    setting_type = 'runtime-global',
    default_value = true,
    order = 'a',
  },
})

if pcall(require, 'tests.debug') then
  data:extend({
    {
      type = 'bool-setting',
      name = 'shm-orbital-logistics-debug',
      setting_type = 'startup',
      default_value = false,
      order = 'z',
    },
  })
end
