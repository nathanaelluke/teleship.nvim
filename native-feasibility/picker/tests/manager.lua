local upstream = assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/"
local expected_list = assert(loadfile(upstream .. "algos/linked_list.lua"))()
package.loaded["telescope.algos.linked_list"] = expected_list
local plenary = vim.env.PLENARY_DIR or vim.env.UPSTREAM_DIR .. "/../plenary"
vim.opt.runtimepath:append(plenary)
package.loaded["telescope.log"] = assert(loadfile(upstream .. "log.lua"))()
vim.opt.runtimepath:remove(plenary)
local expected_manager = assert(loadfile(upstream .. "entry_manager.lua"))()
package.loaded["telescope.algos.linked_list"] = nil
package.loaded["telescope.log"] = nil
local List = require("telescope.algos.linked_list")
local Manager = require("telescope.entry_manager")
local additions, mutations = 0, 0
local function checked_equal(a, b, context)
  if not vim.deep_equal(a, b) then
    error(("%s: expected %s, got %s"):format(context, vim.inspect(a), vim.inspect(b)))
  end
end

local function snapshot(list)
  local values = {}
  local previous, tracked
  for index, value, node in list:ipairs() do
    assert(previous == node.prev and (not previous or previous.next == node))
    if node == list._tracked_node then tracked = index end
    values[index], previous = value, node
    assert(index <= list.size, "linked-list cycle")
  end
  assert(not previous or previous == list.tail)
  return { values = values, tracked = tracked, item = list.tracked, track = list.track_at, size = list.size }
end

local function anchor(list, index)
  local node = list.head
  for _ = 2, index do node = node.next end
  return node
end

math.randomseed(263)
for _, track in ipairs({ 1, 2, 7, 19 }) do
  local a, b = expected_list:new({ track_at = track }), List:new({ track_at = track })
  for i = 1, 90 do
    local op = math.random(4)
    local pos = math.random(math.max(a.size, 1))
    for _, list in ipairs({ a, b }) do
      if op == 1 or list.size == 0 then list:append(i)
      elseif op == 2 then list:prepend(i)
      elseif op == 3 then list:place_after(pos + 1, anchor(list, pos), i)
      else list:place_before(pos, anchor(list, pos), i) end
    end
    checked_equal(snapshot(a), snapshot(b), "list mutation " .. i)
    mutations = mutations + 1
  end
  for _, size in ipairs({ 100, 90, 84, 30, 15, 1 }) do
    a:truncate(size)
    b:truncate(size)
    checked_equal(snapshot(a), snapshot(b), "truncate " .. size)
    mutations = mutations + 1
  end
end

local function group(module, limit)
  local g = { log = {}, info = { untouched = 12 }, picker = {} }
  g.picker.tiebreak = function(current, previous, prompt)
    assert(prompt == "query")
    g.log[#g.log + 1] = { "tie", current.id, previous.id, g.info.looped }
    return current.priority < previous.priority
  end
  g.manager = module:new(limit, function(picker, index, entry, score, insert)
    assert(picker == g.picker)
    g.log[#g.log + 1] = { "show", index, entry.id, score, insert, g.info.looped, g.manager.worst_acceptable_score }
  end, g.info)
  return g
end

local function check_group(a, b, score, entry)
  local expected, actual = a.manager, b.manager
  expected:add_entry(a.picker, score, entry, "query")
  actual:add_entry(b.picker, score, entry, "query")
  additions = additions + 1
  local label = "add " .. additions
  checked_equal(a.log, b.log, label .. " callback trace")
  a.log, b.log = {}, {}
  assert(expected.worst_acceptable_score == actual.worst_acceptable_score, label .. " cutoff")
  assert(expected:num_results() == actual:num_results())
  assert(expected:find_entry(entry) == actual:find_entry(entry))
  assert(actual:find_entry({}) == expected:find_entry({}))
  checked_equal(a.info, b.info, label .. " statistics")
  local oracle, result = expected:iter(), actual:iter()
  for _ = 1, expected:num_results() do assert(rawequal(oracle(), result()), label .. " order") end
  assert(oracle() == nil and result() == nil)
  local i = math.random(expected:num_results())
  assert(expected:get_entry(i) == actual:get_entry(i))
  assert(expected:get_ordinal(i) == actual:get_ordinal(i))
  assert(expected:get_score(i) == actual:get_score(i))
  assert(actual:get_entry(0) == nil and actual:get_score(actual:num_results() + 1) == nil)
  if additions % 13 == 0 then
    checked_equal(snapshot(expected.linked_states), snapshot(actual.linked_states), label .. " links")
  end
end

local scores = { -math.huge, -2, -0.75, 0, 0.1, 0.1 + 2^-55, 0.5, 0.5, 0.6, 0.99, 1, 2, 22, math.huge }
for _, limit in ipairs({ 1, 2, 5, 23, 90 }) do
  local a, b = group(expected_manager, limit), group(Manager, limit)
  for i = 1, 100 do
    local entry = { id = i, priority = math.random(7), ordinal = tostring(i) }
    local score = scores[math.random(#scores)]
    if i % 25 == 0 then score = nil end
    check_group(a, b, score, entry)
  end
end

-- A full page of ties must not suppress a later callback or the terminal
-- insertion when the configured picker is taller than the 256-row frame.
local a, b = group(expected_manager, 280), group(Manager, 280)
for i = 1, 281 do
  check_group(a, b, i <= 260 and 0.25 or 0.5, { id = i, priority = i, ordinal = tostring(i) })
end
check_group(a, b, 0.25, { id = 282, priority = 258, ordinal = "later" })

print(("PASS: %d native linked-list changes and %d ranking comparisons"):format(mutations, additions))
