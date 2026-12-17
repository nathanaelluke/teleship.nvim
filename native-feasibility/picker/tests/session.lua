-- External extension-style fixtures only. No Lua module is on the runtime path.
local S = require("telescope._session")
local state = require("telescope.state")
local actions = require("telescope.actions.state")
assert(debug.getinfo(S.new).what == "C" and debug.getinfo(state.set_status).what == "C")
local a = vim.api
local prompt = a.nvim_create_buf(false, true)
local result = a.nvim_create_buf(false, true)
local rows = { { value = "alpha" }, { value = "beta" }, { value = "gamma" } }
local order, rendered, observed = {}, 0, {}
local owner
local err = { reason = "intentional" }
local function run(text, session, generation)
  assert(session == owner and session._generation == generation)
  assert(actions.get_current_line() == text and session:_get_prompt() == text)
  observed[#observed + 1] = text
  if text == "error" then error(err) end
  if text == "defer" then return nil end
  if text == "recursive" then session:query("winner"); return { rows[1] } end
  if text == "winner" then return { rows[2] } end
  if text == "closed" then session:close(); return { rows[1] } end
  return rows
end
local function render(session, entries, selected)
  assert(session == owner and session:get_selection_row() == selected)
  assert(session:get_selection() == entries[selected + 1])
  local lines = {}
  for i, row in ipairs(entries) do lines[i] = row.value end
  a.nvim_buf_set_lines(result, 0, -1, false, lines)
  rendered = rendered + 1
end
owner = S.new {
  prompt_bufnr = prompt, status = { results_bufnr = result }, entries = rows, scroll_strategy = "cycle",
  on_query = run, on_render = render,
  on_close = function(picker)
    order[#order + 1] = "close"
    assert(picker.closed and not picker.on_query and not actions.get_current_picker(prompt))
  end,
  on_select = function(entry, session)
    order[#order + 1] = "select"
    assert(entry == rows[2] and session == owner and session.closed)
    return entry, nil, 42
  end,
}
assert(owner.closed == false and owner:get_selection() == rows[1])
assert(state.get_status(prompt).results_bufnr == result and actions.get_current_picker(prompt) == owner)
assert(actions.get_selected_entry() == rows[1])
assert(vim.deep_equal(state.get_existing_prompt_bufnrs(), { prompt }))
owner:render()
assert(rendered == 1 and a.nvim_buf_get_lines(result, 1, 2, false)[1] == "beta")
owner:move_selection(-1)
assert(owner:get_selection() == rows[3] and actions.get_selected_entry() == rows[3])
owner:toggle_selection()
owner:set_selection(1)
owner:toggle_selection()
assert(owner:get_multi_selection()[1] == rows[3] and owner:get_multi_selection()[2] == rows[2])
local first = owner:defer_query("superseded")
local last = owner:defer_query("winner")
assert(first < last and vim.wait(3000, function() return #observed > 0 end, 2))
assert(#observed == 1 and observed[1] == "winner" and owner:get_selection() == rows[2])
assert(not owner:set_rows({ rows[1] }, first))
assert(owner:set_rows(rows, last) and owner:get_selection() == rows[1])
owner:query("recursive")
assert(owner:get_selection() == rows[2] and owner:_get_prompt() == "winner", "nested query overwrote new result")
local bytes = string.char(255, 0, 34, 92, 10, 1)
assert(owner:query(bytes) == rows and owner:_get_prompt() == bytes)
for _ = 1, 200 do
  local ok, problem = pcall(owner.query, owner, "error")
  assert(not ok and problem == err, "error object lost")
  assert(owner:query("winner")[1] == rows[2], "state damaged by exception")
end
owner:defer_query("late")
local chosen, skipped, code = owner:select()
assert(chosen == rows[2] and skipped == nil and code == 42)
assert(vim.deep_equal(order, { "close", "select" }))
assert(owner.closed and not owner:close() and not owner:set_rows(rows))
local barrier
vim.schedule(function() barrier = true end)
assert(vim.wait(3000, function() return barrier end, 1))
assert(observed[#observed] ~= "late", "stale scheduled query escaped close")
local weak = setmetatable({}, { __mode = "v" })
local retained
do
  local cb = function() return { rows[1] } end
  weak[1] = cb
  retained = S.new { on_query = cb }
end
collectgarbage(); collectgarbage()
assert(type(weak[1]) == "function", "GC lost a live callback")
retained:close()
collectgarbage(); collectgarbage()
assert(not weak[1], "callback leaked after close")
local old = S.new { prompt_bufnr = prompt }
local new = S.new { prompt_bufnr = prompt, on_close = function() error(err) end }
old:close()
assert(actions.get_current_picker(prompt) == new, "stale close cleared newer status")
local ok, problem = pcall(new.close, new)
assert(not ok and problem == err and new.closed and not actions.get_current_picker(prompt))
owner = S.new { prompt_bufnr = prompt, on_query = run }
owner:query("closed")
assert(owner.closed and not owner.rows and not actions.get_current_picker(prompt))
a.nvim_buf_delete(prompt, { force = true })
a.nvim_buf_delete(result, { force = true })
print("PASS: native session callback identity, result buffers, deferred/reentrant queries, close, GC and errors")
