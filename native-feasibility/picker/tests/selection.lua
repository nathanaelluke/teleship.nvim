-- Require the port through Neovim's normal loader and load the pinned
-- upstream files in isolation, so their per-module counters start together.
local dir = assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/pickers/"
local expected_scroll = assert(loadfile(dir .. "scroller.lua"))()
local expected_multi = assert(loadfile(dir .. "multi.lua"))()
local scroll = require("telescope.pickers.scroller")
local multi = require("telescope.pickers.multi")
local comparisons = 0
local function compare(reference, port, ...)
  local ok, expected = pcall(reference, ...)
  local success, actual, extra = pcall(port, ...)
  if not ok and not success then
    -- Strip implementation-specific filename, line number and traceback.
    expected = expected:match(":%d+: ([^\n]+)") or expected
    actual = actual:match(":%d+: ([^\n]+)") or actual
  end
  assert(ok == success and expected == actual and extra == nil,
    ("case %s: expected %s, got %s"):format(vim.inspect({ ... }), expected, actual))
  comparisons = comparisons + 1
end

for _, sort in ipairs({ "ascending", "descending" }) do
  for _, op in ipairs({ "better", "worse" }) do
    compare(expected_scroll[op], scroll[op], sort)
  end
  for _, height in ipairs({ 0, 1, 2, 9, 10, 23 }) do
    for _, count in ipairs({ 0, 1, 2, 3, 4, 7, 9, 10, 23, 112 }) do
      for _, op in ipairs({ "top", "middle", "bottom" }) do
        compare(expected_scroll[op], scroll[op], sort, height, count)
      end
      for _, strategy in ipairs({ "cycle", "limit" }) do
        local expected = expected_scroll.create(strategy, sort)
        local actual = scroll.create(strategy, sort)
        for _, row in ipairs({ -30, -1, 0, 1, 4, count - 1, height - count, height - 1, height, height + 30 }) do
          compare(expected, actual, height, count, row)
        end
      end
    end
  end
end
compare(expected_scroll.create, scroll.create, "other", "ascending")
compare(expected_scroll.create, scroll.create, nil, "descending")
compare(expected_scroll.create, scroll.create, "cycle", "other")
compare(expected_scroll.create, scroll.create, "other", "other")
compare(expected_scroll.create("limit", "descending"), scroll.create("limit", "descending"), -3, 0, -4)
for _, op in ipairs({ "top", "middle", "bottom", "better", "worse" }) do
  compare(expected_scroll[op], scroll[op], "other", 10, 5)
end

local keys = {
  { value = "dup" }, { value = "dup" }, function() end,
  false, true, 0, "0", "key\0with\ntabs\t" .. string.char(255),
}
for i = 1, 30 do keys[#keys + 1] = { value = i } end
local instances = {}
for i = 1, 3 do instances[i] = { expected_multi:new(), multi:new() } end
local changes = 0
local function change(index, op, key)
  local expected, actual = unpack(instances[index])
  local ok, err = pcall(expected[op], expected, key)
  local success, problem = pcall(actual[op], actual, key)
  assert(ok == success and (ok or err:match("table index is .+") == problem:match("table index is .+")),
    ("multiselect %s: %s / %s"):format(op, tostring(err), tostring(problem)))
  for _, entry in ipairs(keys) do
    assert(expected:is_selected(entry) == actual:is_selected(entry), "selection ordinal mismatch")
  end
  local want, got = expected:get(), actual:get()
  assert(#want == #got, "wrong multi-selection count")
  for i = 1, #want do assert(rawequal(want[i], got[i]), "selection identity or order changed") end
  changes = changes + 1
end

change(1, "add", keys[1])
change(2, "toggle", keys[1])
change(1, "add", keys[2])
change(1, "add", keys[1])
change(3, "drop", keys[1])
change(1, "toggle", keys[2])
change(2, "add", nil)
change(2, "toggle", 0 / 0)
for _, key in ipairs(keys) do change(3, "add", key) end
local ops = { "add", "drop", "toggle" }
math.randomseed(97)
for _ = 1, 256 do
  change(math.random(3), ops[math.random(#ops)], keys[math.random(#keys)])
end
print(("PASS: %d native scroller and %d multiselect comparisons"):format(comparisons,changes))
