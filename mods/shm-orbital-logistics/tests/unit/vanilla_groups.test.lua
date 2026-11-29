local vanilla_groups = require('prototypes.vanilla_groups')

describe('vanilla logistic groups of a force', function()
  it('reads items with their quality by slot and keeps the slot as the position', function()
    local items = vanilla_groups.items({
      [4] = { value = { type = 'item', name = 'coal', quality = 'normal' }, min = 20 },
      [1] = { value = { type = 'item', name = 'iron-plate' }, min = 100.7 },
      [2] = { value = { type = 'item', name = 'copper-plate', quality = 'epic' }, min = 50 },
      [3] = { value = { type = 'virtual', name = 'signal-A' }, min = 1 },
      [5] = { value = { type = 'item', name = 'stone' }, min = -4 },
    })
    -- Signals stay out; an item of any quality is an item of the group.
    assert_eq(#items, 4)
    assert_eq({ items[1].name, items[1].quality, items[1].min, items[1].pos }, { 'iron-plate', 'normal', 100, 1 })
    assert_eq({ items[2].name, items[2].quality, items[2].min, items[2].pos }, { 'copper-plate', 'epic', 50, 2 })
    assert_eq({ items[3].name, items[3].min, items[3].pos }, { 'coal', 20, 4 })
    assert_eq({ items[4].name, items[4].min, items[4].pos }, { 'stone', 0, 5 })
    assert_eq(vanilla_groups.items(nil), {})
  end)

  it('gives a unique group name after the taken ones', function()
    assert_eq(vanilla_groups.unique_name({}, 'Iron'), 'Iron')
    assert_eq(vanilla_groups.unique_name({ Iron = true }, 'Iron'), 'Iron 2')
    assert_eq(vanilla_groups.unique_name({ Iron = true, ['Iron 2'] = true }, 'Iron'), 'Iron 3')
    assert_eq(vanilla_groups.unique_name({ Group = true }, ''), 'Group 2')
    assert_eq(vanilla_groups.unique_name({}, nil), 'Group')
  end)
end)
