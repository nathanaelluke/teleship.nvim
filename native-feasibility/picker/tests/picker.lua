local api = vim.api
assert(debug.getinfo(require("telescope.pickers").new).what=="C")
assert(not pcall(require, "plenary.async"), "Plenary should be absent")
local function check(value, label) assert(value, label) end
local function wait_for(picker, predicate, label)
  local ok = vim.wait(3000, function() return picker.error or predicate() end, 1)
  assert(ok and not picker.error, picker.error or label)
end
local function equal(value, expected, label)
  assert(vim.deep_equal(value, expected), label .. ": " .. vim.inspect(value))
end
local function submit(buf, key)
  for _, map in ipairs(api.nvim_buf_get_keymap(buf, "n")) do
    if map.lhs == key then return map.callback() end
  end
  error("missing mapping " .. key)
end
require("telescope").setup({ defaults = { temp__scrolling_limit = 8 } })
local f = require "telescope.finders"
local pickers = require "telescope.pickers"
local sorters = require "telescope.sorters"
local state = require "telescope.actions.state"
local actions = require "telescope.actions"
local stock = require "telescope.state"
local origin = api.nvim_get_current_win()
local input, display_count = {}, 0
for _, name in ipairs({ "four", "skip.tmp", "three", "two", "one" }) do
  input[#input + 1] = {
    value = name, ordinal = name, marker = {},
    display = function(entry, picker)
      assert(picker.finder and entry.marker)
      display_count = display_count + 1
      return entry.value:upper(), { { { 0, 1 }, "Title" } }
    end,
  }
end
local function table_finder()
  return f.new_table({ results = input, entry_maker = function(row) return row end })
end
local sequence, completed, chosen = {}, 0, nil
local sorter = sorters.new({
  init = function() sequence[#sequence + 1] = "init" end,
  start = function(_, q) sequence[#sequence + 1] = "start " .. q end,
  finish = function(_, q) sequence[#sequence + 1] = "finish " .. q end,
  destroy = function() sequence[#sequence + 1] = "destroy" end,
  scoring_function = function(_, query, ordinal, row)
    if not ordinal:find(query, 1, true) then return -1 end
    return row.index
  end,
  highlighter = function(_, query, display)
    local i, j = display:find(query:upper(), 1, true)
    return i and { { start = i, finish = j } } or {}
  end,
})
local attached = {}
local p
p = pickers.new({
  prompt_title = "User title", initial_mode = "normal", sorting_strategy = "ascending",
  selection_strategy = "follow", default_selection_index = 2, previewer = false,
  file_ignore_patterns = { "%.tmp$" }, sorter = sorter,
  on_input_filter_cb = function(q) return { prompt = q:gsub("^!", "") } end,
  attach_mappings = function(buf)
    assert(state.get_current_picker(buf) == p)
    attached[#attached + 1] = "user"
    return true
  end,
  on_select = function(entry, query, picker) assert(picker == p); chosen = entry end,
}, {
  prompt_title = "Default", finder = table_finder(),
  attach_mappings = function() attached[#attached + 1] = "default" end,
})
p:register_completion_callback(function(self) assert(self == p); completed = completed + 1 end)
assert(select("#", p:find()) == 0, "picker:find returned a value")
wait_for(p, function() return completed == 1 end, "first query")
equal(attached, { "default", "user" }, "mapping order")
equal(p.prompt_title, "User title", "options precedence")
equal(sequence, { "init", "start ", "finish " }, "sorter start")
check(p.manager:num_results() == 4 and display_count == 4, "file ignore pattern or display")
check(p:get_selection() == input[3] and state.get_selected_entry() == input[3], "lost entry identity")
check(state.get_current_picker(p.prompt_bufnr):get_selection() == input[3], "host returned projected row")
check(p:get_row(2) == 1 and p:get_index(1) == 2 and p:get_selection_row() == 1, "row/index mapping")
check(api.nvim_buf_get_lines(p.results_bufnr, 0, 1, false)[1]:match("FOUR$"), "display callback")
check(#api.nvim_buf_get_extmarks(p.results_bufnr, api.nvim_get_namespaces().telescope_entry, 0, -1, {}) >= 4,
  "missing display highlights")
p:toggle_selection()
p:move_selection(1)
p:add_selection(p:get_selection_row())
local marked = p:get_multi_selection()
check(marked[1] == input[3] and marked[2] == input[4], "wrong multi-selection order")
p:remove_selection(1)
check(#p:get_multi_selection() == 1 and p:get_multi_selection()[1] == input[4], "drop selection")
p:set_prompt("!t")
wait_for(p, function() return completed == 2 end, "query change")
check(state.get_current_line() == "t" and p:_get_prompt() == "!t", "input filter")
check(p.manager:num_results() == 2 and p:get_selection() == input[4], "follow selection")
p:set_prompt("h", false)
wait_for(p, function() return completed == 3 end, "append prompt")
check(p:get_selection() == input[3] and p:_get_prompt() == "!th", "follow fallback")
p:refresh(table_finder(), { reset_prompt = true, new_prefix = { "?> ", "Title" } })
wait_for(p, function() return completed == 4 end, "refresh")
check(p.prompt_prefix == "?> " and #p:get_multi_selection() == 0, "refresh options")
p:add_selection(0)
p:add_selection(2)
local deleted = {}
p:delete_selection(function(entry)
  deleted[#deleted + 1] = entry.value
  return entry.value ~= "two"
end)
wait_for(p, function() return completed == 5 end, "delete")
equal(deleted, { "two", "four" }, "deletion order")
check(p.manager:num_results() == 3 and p.finder.results[3] == input[4], "deletion veto")
p:set_selection(0)
actions.move_selection_next(p.prompt_bufnr)
check(p:get_selection() == input[4], "action navigation")
local prompt = p.prompt_bufnr
submit(prompt, "<CR>")
check(chosen == input[4] and p.closed and sequence[#sequence] == "destroy", "select lifecycle")
check(state.get_selected_entry() == input[4], "selection unavailable to a post-close mapping")
check(not state.get_current_picker(prompt) and api.nvim_get_current_win() == origin, "window cleanup")

-- Descending order is virtual-buffer aligned with the best item at the end.
local d = pickers.new({ initial_mode = "normal", temp__scrolling_limit = 6 }, {
  finder = f.new_dynamic({ fn = function(q) return { q .. "1", q .. "2", q .. "3" } end }),
  default_text = "x", sorting_strategy = "descending", selection_strategy = "row",
})
assert(select("#", d:find()) == 0, "picker:find returned a value")
wait_for(d, function() return d:get_selection() ~= nil end, "dynamic finder")
equal(api.nvim_buf_get_lines(d.results_bufnr, 0, -1, false), { "", "", "", "  x3", "  x2", "> x1" }, "descending")
check(d:get_selection_row() == 5 and d:get_selection().value == "x1", "descending selection")
d:move_selection(-1)
d:set_prompt("y")
wait_for(d, function() return d:get_selection().value == "y2" end, "row selection")
d:close()

local streamed = 0
local o = pickers.new({ initial_mode = "normal", sorting_strategy = "ascending" }, {
  finder = f.new_oneshot_job({ "printf", "alpha\\nbeta\\nlast" }),
  sorter = sorters.get_substr_matcher(),
  _completion_callbacks = { function() streamed = streamed + 1 end },
})
assert(select("#", o:find()) == 0, "picker:find returned a value")
wait_for(o, function() return streamed == 1 end, "standalone one-shot")
check(o.manager:num_results() == 3, "unterminated record")
o:set_prompt("bet")
wait_for(o, function() return streamed == 2 end, "cache replay")
check(o.manager:num_results() == 1 and o:get_selection().value == "beta", "replay filtering")
o:close()

local live = pickers.new({ initial_mode = "normal", previewer = false }, {
  finder = f.new_job(function(q)
    if q == "" then return { "sleep", "2" } end
    return { "printf", "%s\\n", q }
  end),
})
assert(select("#", live:find()) == 0, "picker:find returned a value")
live:set_prompt("fresh")
wait_for(live, function() return live:get_selection() ~= nil end, "live replacement")
check(live:get_selection().value == "fresh", "stale job result")
actions.close(live.prompt_bufnr)
check(live.closed and #stock.get_existing_prompt_bufnrs() == 0, "status leak")

for _, strategy in ipairs({ "none", "closest", "reset" }) do
  local x = pickers.new({ initial_mode = "normal", selection_strategy = strategy, default_selection_index = 2 },
    { finder = f.new_table({ "abc", "def" }), default_text = "a" })
  assert(select("#", x:find()) == 0, "picker:find returned a value")
  check(not x.error, x.error)
  if strategy == "none" then check(x:get_selection() == nil, "none strategy")
  else check(x:get_selection().value == (strategy == "closest" and "abc" or "def"), strategy) end
  x:close()
end
-- A typed filename:line:column changes the selected entry, not the query
-- passed to the finder or sorter. New non-location prompts clear the state.
local searched
local located = pickers.new({ initial_mode = "normal", sorting_strategy = "ascending",
  __locations_input = true, default_text = "src/test.lua:17:4",
  finder = f.new_dynamic({ fn = function(query) searched = query; return { query, "other" } end }),
})
assert(select("#", located:find()) == 0, "picker:find returned a value")
check(not located.error, located.error)
equal(searched, "src/test.lua", "location stripped before searching")
equal(state.get_current_line(), "src/test.lua:17:4", "original location prompt")
local function location_of_selected()
  local e = located:get_selection()
  return {e.lnum, e.col, e.colend}
end
equal(location_of_selected(), {17, 4, 5}, "location selection")
located:move_selection(1)
equal(location_of_selected(), {17, 4, 5}, "location follows movement")
located:_do_selection("src/test.lua")
check(located:get_selection().value == "src/test.lua", "strategy reset")
located:set_prompt("other:93")
wait_for(located, function() return searched == "other" end, "line-only prompt")
equal(location_of_selected(), {93, 1, 0}, "line-only selection")
located:set_prompt("no-location")
wait_for(located, function() return searched == "no-location" end, "clear location")
check(stock.get_global_key("prompt_location") == nil, "location leaked")
located:close()

-- A raw writer spec streams through the Neovim pipe bridge. A line larger
-- than a single OS pipe buffer must reach the consumer without truncation.
local writer = f.new_async_job({
  command_generator = function() return { "cat" } end,
  writer = { command = "sh", args = { "-c", "printf '%090000d\\n%s' 0 tail" } },
})
local written, finished = {}, false
writer("", function(entry) written[#written + 1] = entry.value end, function() finished = true end)
check(vim.wait(4000, function() return finished end, 1), "writer timeout")
check(#written == 2 and written[1] == string.rep("0", 90000) and written[2] == "tail", "writer backpressure")

-- A user previewer owns its window, including across layout changes.
vim.o.columns, vim.o.lines = 160, 45
local previews, closed = {}, {}
local function previewer(id)
  return {
    preview = function(_, entry, status)
      if not entry then return end
      local display = id .. entry.value
      previews[#previews + 1] = display
      local b = status.layout.preview.bufnr
      vim.bo[b].modifiable = true
      api.nvim_buf_set_lines(b, 0, -1, false, { display })
    end,
    teardown = function() closed[#closed + 1] = id end,
  }
end
local preview = pickers.new({ finder = f.new_table({ "a", "b" }), initial_mode = "normal",
  sorting_strategy = "ascending", previewer = { previewer("A"), previewer("B"), previewer("C") },
  layout_config = { horizontal = { preview_cutoff = 1 } } })
assert(select("#", preview:find()) == 0, "picker:find returned a value")
check(preview.preview_bufnr and previews[#previews] == "Aa", preview.error or "initial preview")
preview:move_selection(1)
preview:cycle_previewers(-1)
check(previews[#previews] == "Cb", "previous previewer")
local layout = require "telescope.actions.layout"
layout.toggle_preview(preview.prompt_bufnr)
check(not preview.preview_bufnr and state.get_current_picker(preview.prompt_bufnr) == preview, "hide preview")
preview:cycle_previewers(1)
layout.toggle_preview(preview.prompt_bufnr)
check(preview.preview_bufnr and previews[#previews] == "Ab", "restore preview")
preview:close()
equal(closed, { "A", "B", "C" }, "previewer teardown")
print("PASS: native public picker lifecycle, filters, jobs, location, preview and mark identity")
