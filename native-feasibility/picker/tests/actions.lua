local api = vim.api
local actions = require("telescope.actions")
assert(debug.getinfo(actions.select_default._func.select_default).what=="C")
local directory = vim.fn.tempname()
vim.fn.mkdir(directory, "p")
local path = directory .. "/item.txt"
vim.fn.writefile({ "first", "second", "third" }, path)
local history_file = directory .. "/history"
require("telescope").setup({ defaults = { history = { path = history_file, limit = 5 }, previewer = false } })
local set = require("telescope.actions.set")
local state = require("telescope.actions.state")
local generate = require("telescope.actions.generate")
local entries = {}
for i, text in ipairs({ "first", "second", "third" }) do
  entries[i] = { value = text, ordinal = text, display = text, filename = path, lnum = i, col = 2 }
end
local count = 0
for line in io.lines(vim.env.UPSTREAM_DIR .. "/lua/telescope/actions/init.lua") do
  local key = line:match("^actions%.([%w_]+) = ")
  if key then
    assert(rawget(actions, key) and type(actions[key].replace) == "function", "missing action: " .. key)
    count = count + 1
  end
end
assert(count > 80)
local function run(opts)
  opts = vim.tbl_extend("force", {
    initial_mode = "normal", prompt_title = "Examples", previewer = false, sorting_strategy = "ascending",
    finder = require("telescope.finders").new_table({ results = entries, entry_maker = function(v) return v end }),
  }, opts or {})
  local picker = require("telescope.pickers").new(opts)
  local ready = false
  picker:register_completion_callback(function() ready = true end)
  picker:find()
  assert(vim.wait(3000, function() return ready or picker.error end, 2) and not picker.error, picker.error or "picker timeout")
  return picker, picker.prompt_bufnr
end

local function key(prompt, lhs)
  for _, m in ipairs(api.nvim_buf_get_keymap(prompt, "n")) do
    if m.lhs == lhs then return m.callback() end
  end
  error("missing key " .. lhs)
end

local selected
local p, buf = run({
  attach_mappings = function()
    actions.select_default:replace(function(prompt)
      selected = state.get_selected_entry()
      actions.close(prompt)
    end)
    return true
  end,
})
actions.move_to_middle(buf)
assert(p:get_selection() == entries[2], "move to middle")
actions.move_to_bottom(buf)
assert(p:get_selection() == entries[3], "move to bottom")
actions.move_selection_next(buf)
assert(p:get_selection() == entries[1], "cycle next")
actions.move_selection_worse(buf)
assert(p:get_selection() == entries[2], "move worse")
key(buf, "<CR>")
assert(selected == entries[2] and p.closed, "default mapping did not honor replace")

p, buf = run()
actions.select_all(buf)
assert(#p:get_multi_selection() == 3)
actions.remove_selection(buf)
assert(#p:get_multi_selection() == 2)
actions.toggle_all(buf)
assert(#p:get_multi_selection() == 1 and p:get_multi_selection()[1] == entries[1])
actions.drop_all(buf)
assert(#p:get_multi_selection() == 0)
local combined = actions.toggle_selection + actions.move_selection_next
combined(buf)
combined(buf)
assert(p:get_selection() == entries[3] and #p:get_multi_selection() == 2)
actions.smart_send_to_qflist(buf)
local qf = vim.fn.getqflist()
assert(#qf == 2 and qf[1].lnum == 1 and qf[2].lnum == 2 and qf[1].col == 2, vim.inspect(qf))

p, buf = run({ sorting_strategy = "descending" })
actions.move_selection_worse(buf)
assert(p:get_selection() == entries[2])
actions.smart_send_to_loclist(buf)
assert(#vim.fn.getloclist(0) == 3)

p, buf = run()
local keymaps = { { "a", "alpha" }, { "b", "beta" }, { "c", "which_key" }, { "d", "nop" } }
for _, binding in ipairs(keymaps) do
  vim.keymap.set("n", binding[1], function() end, { buffer = buf, desc = "telescope|" .. binding[2] })
end
local toggle = generate.which_key({ max_height = 8, name_width = 16, line_padding = 0 })
toggle(buf)
local hints = vim.fn.bufnr("_TelescopeWhichKey")
assert(hints > 0, "which-key float not found")
local labels = table.concat(api.nvim_buf_get_lines(hints, 0, -1, false), "\n")
assert(labels:find("alpha", 1, true) and labels:find("beta", 1, true), labels)
assert(not labels:find("which_key", 1, true) and not labels:find("nop", 1, true), labels)
toggle(buf)
assert(not api.nvim_buf_is_valid(hints), "which-key float did not close")
local previous = state.get_current_history()
previous:append("first", p)
actions.cycle_history_prev(buf)
assert(p:_get_prompt() == "first")
actions.cycle_history_next(buf)
assert(p:_get_prompt() == "")
actions.close(buf)

p, buf = run({ default_text = "item" })
local before = p._multi
p:toggle_selection()
generate.refine(buf, { prompt_to_prefix = true, sorter = false, push_history = false })
assert(vim.wait(2000, function() return p:_get_prompt() == "" and p._multi == before end, 2))
assert(p.prompt_prefix:find("item", 1, true), p.prompt_prefix)
actions.close(buf)

p, buf = run()
local command
set.edit:replace(function(_, cmd) command = cmd end)
actions.select_vertical(buf)
assert(command == "vnew")
actions.file_split(buf)
assert(command == "new")
actions.close(buf)
p, buf = run()
actions.select_vertical(buf)
assert(p.closed and api.nvim_buf_get_name(0) == path and #api.nvim_tabpage_list_wins(0) == 2, "vertical split")
vim.cmd.close()
assert(vim.wait(2000, function()
  local f = io.open(history_file, "rb")
  if not f then return false end
  local text = f:read("*a")
  f:close()
  return text:find("first", 1, true) ~= nil
end, 2), "history did not persist")
local function drain()
  local done = false
  vim.schedule(function() vim.schedule(function() done = true end) end)
  assert(vim.wait(1000, function() return done end, 1))
end
p, buf = run()
key(buf, "?")
drain()
local first_hint = vim.fn.bufnr("_TelescopeWhichKey")
assert(first_hint > 0 and api.nvim_buf_is_valid(first_hint), "mapping immediately dismissed its own hints")
key(buf, "j")
drain()
assert(not api.nvim_buf_is_valid(first_hint), "next mapping did not dismiss hints")
actions.which_key(buf, { close_with_action = false })
drain()
local persistent_hint = vim.fn.bufnr("_TelescopeWhichKey")
key(buf, "j")
drain()
assert(persistent_hint > 0 and api.nvim_buf_is_valid(persistent_hint))
actions.close(buf)
drain()
assert(not api.nvim_buf_is_valid(persistent_hint), "hints leaked after prompt closed")

vim.fn.delete(directory, "rf")
print(("PASS: %d action exports; custom mappings, multi, quickfix, location list, hints, history, refine, split"):format(count))
