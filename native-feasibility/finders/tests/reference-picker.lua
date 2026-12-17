-- Test the compiled finder module in the pinned upstream picker.
local root = assert(vim.env.SHIP_FINDER_NATIVE)
package.preload["telescope.finders"] = assert(package.loadlib(
  root .. "/lua/telescope/finders.so", "luaopen_telescope_finders"))
local original = vim.system
local stats = { command = 0 }
vim.system = function(...)
  stats.command = stats.command + 1
  return original(...)
end
require("telescope").setup({})
local state = require "telescope.actions.state"
local actions = require "telescope.actions"
local builtin = require "telescope.builtin"
local cwd = vim.fn.tempname()
vim.fn.mkdir(cwd, "p")
vim.fn.writefile({ "something", "needle_one" }, cwd .. "/alpha.txt")
vim.fn.writefile({ "needle_two" }, cwd .. "/beta.txt")
local function wait_for(name)
  local p = assert(state.get_current_picker(vim.api.nvim_get_current_buf()))
  local ok = vim.wait(4000, function()
    local entry = p:get_selection()
    return entry and (entry.filename or entry.value):find(name, 1, true)
  end, 5)
  assert(ok, "no matching " .. name .. ": " .. vim.inspect({ stats = stats, selection = p:get_selection() }))
  return p
end
local ok, err = pcall(function()
  builtin.find_files({ cwd = cwd, default_text = "alpha", previewer = false })
  local p = wait_for("alpha.txt")
  local launched = stats.command
  p:set_prompt("beta")
  wait_for("beta.txt")
  assert(stats.command == launched, "editing a one-shot query relaunched the process")
  actions.close(p.prompt_bufnr)
  builtin.live_grep({ cwd = cwd, default_text = "needle_one", previewer = false })
  local live = wait_for("alpha.txt")
  assert(live:get_selection().lnum == 2)
  live:set_prompt("needle_two")
  wait_for("beta.txt")
  assert(live:get_selection().lnum == 1)
  actions.close(live.prompt_bufnr)
end)
vim.fn.delete(cwd, "rf")
assert(ok, err)
assert(stats.command >= 3, vim.inspect(stats))
print("PASS: pinned Telescope find_files and live_grep use the Ship finders through prompt edits")
