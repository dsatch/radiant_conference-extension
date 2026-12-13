# A conference group tree and registrations for the status tests. Loaded
# by the tests and by the separate Ruby that runs the old code.
module StatusFixtures
  # id, name, ancestry, position
  GROUPS = [
    [1, "Conference 2027", nil, 0],
    [2, "Day 1", "1", 2], [3, "Day 2", "1", 1],
    [21, "Field trip", "1/2", 2], [22, "Dinner", "1/2", 1], [211, "Bus", "1/2/21", 0],
    [31, "Mill tour", "1/3", 0], [32, "Forest walk", "1/3", 0],
    [12, "Twelve", nil, 5], [120, "Under twelve", "12", 0],
    [99, "Waikato branch", nil, 3], [98, "Waikato committee", "99", 0]
  ].freeze

  # id, single_or_couple, paid_at, payment_method, group_ids, partner_group_ids
  SUBSCRIPTIONS = [
    [5, "single", "2026-11-03", "online", [1, 2, 3, 21, 31], []],
    [6, "couple", "2026-11-03", "online", ["1", "2", "3", "21", "32"], [22, 31]],
    [7, "couple", "2026-11-04", "cheque", [2, 22, 211], [21]],
    [8, "single", nil, "online", [3], []],
    [9, "couple", nil, nil, [], []],
    [10, "Couple", "2026-11-05", "no-charge", [3, 31, 120, 99], [32, 2]]
  ].freeze

  IDS = GROUPS.map(&:first).freeze
end
