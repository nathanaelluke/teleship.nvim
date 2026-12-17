
-- Test-only: two custom previewers may share a live pane, but only the
-- last active eligible preview buffer should survive picker close.
local a, E = vim.api, vim.env
if E.PREVIEW_KEEP_STOCK then
  vim.opt.rtp:prepend(assert(E.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(E.UPSTREAM_DIR))
  vim.cmd.runtime("plugin/telescope.lua")
elseif E.R then
  vim.opt.rtp:prepend(E.R)
end
local telescope = require("telescope")
if not E.PREVIEW_KEEP_STOCK then
  assert(debug.getinfo(telescope.setup, "S").what == "C")
end
telescope.setup { defaults = {
  history = false, cache_picker = false, initial_mode = "normal",
  layout_config = { preview_cutoff = 0 }, sorting_strategy = "ascending",
} }
vim.o.columns, vim.o.lines = 142, 48
local previews = require("telescope.previewers")
local actions = require("telescope.actions")
local picker = require("telescope.pickers")
local finders = require("telescope.finders")
local state = require("telescope.state")
local baseline_win, baseline_buf = a.nvim_get_current_win(), a.nvim_get_current_buf()
local function wait(fn) assert(vim.wait(2500, fn, 5), "preview lifecycle timed out") end
local function loop()
  vim.wait(30, function() return false end, 5)
end
local function make(name, keep)
  return previews.new_buffer_previewer {
    title = name, keep_last_buf = keep,
    get_buffer_by_name = function(_, entry) return entry.value .. ".txt" end,
    define_preview = function(self, entry)
      a.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, { name .. ":" .. entry.value })
    end,
  }
end
local function open(list)
  local p = picker.new({}, {
    finder = finders.new_table { results = { "hello" } },
    previewer = list,
  })
  assert(select("#", p:find()) == 0)
  local prompt = a.nvim_get_current_buf()
  wait(function() return list[1].state and list[1].state.bufnr end)
  loop()
  return p, prompt
end
local function close(prompt)
  actions.close(prompt)
  loop()
  assert(a.nvim_get_current_win() == baseline_win and a.nvim_get_current_buf() == baseline_buf)
  assert(not a.nvim_buf_is_valid(prompt))
end
local function delete(buf)
  if a.nvim_buf_is_valid(buf) then a.nvim_buf_delete(buf, { force = true }) end
end
local failed = {}
for _, scenario in ipairs {
  { "both", true, true, false, false, true },
  { "only inactive", true, false, false, false, false },
  { "only active", false, true, false, false, true },
  { "neither", false, false, false, false, false },
  { "back to first", true, true, true, true, false },
} do
  local name, k1, k2, back, want_one, want_two = unpack(scenario)
  local first, second = make("first", k1), make("second", k2)
  local _, prompt = open { first, second }
  local a1 = first.state.bufnr
  actions.cycle_previewers_next(prompt)
  wait(function() return second.state and second.state.bufnr end)
  loop()
  local a2 = second.state.bufnr
  if back then
    actions.cycle_previewers_prev(prompt)
    loop()
    assert(first.state.bufnr == a1)
  end
  close(prompt)
  local got_one, got_two = a.nvim_buf_is_valid(a1), a.nvim_buf_is_valid(a2)
  if got_one ~= want_one or got_two ~= want_two then
    failed[#failed + 1] = ("%s: wanted %s, %s; got %s, %s"):format(name,
      tostring(want_one), tostring(want_two), tostring(got_one), tostring(got_two))
  end
  if want_one and got_one then assert(state.get_global_key("last_preview_bufnr") == a1) end
  if want_two and got_two then assert(state.get_global_key("last_preview_bufnr") == a2) end
  delete(a1)
  delete(a2)
end
for _, action in ipairs { "ordinary", "replace external pane", "override global key" } do
  local previewer = make("preview", true)
  local _, prompt = open { previewer }
  local original = previewer.state.bufnr
  local unrelated = a.nvim_create_buf(false, true)
  a.nvim_buf_set_lines(unrelated, 0, -1, false, { "not owned by any picker" })
  if action == "replace external pane" then
    a.nvim_win_set_buf(previewer.state.winid, unrelated)
  elseif action == "override global key" then
    state.set_global_key("last_preview_bufnr", unrelated)
  end
  close(prompt)
  assert(a.nvim_buf_is_valid(unrelated) and a.nvim_buf_get_lines(unrelated, 0, 1, false)[1]
    == "not owned by any picker", action)
  local retained = a.nvim_buf_is_valid(original)
  if retained ~= (action ~= "override global key") then failed[#failed + 1] = action end
  delete(original)
  delete(unrelated)
end
assert(#failed == 0, table.concat(failed, "\n"))
print("PASS: five multi-previewer retention cases, three global/external buffer ownership cases")

