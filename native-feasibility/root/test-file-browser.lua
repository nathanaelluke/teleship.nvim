-- External extension fixture: unmodified telescope-file-browser, the port's
-- pure native API and Plenary. No upstream or transitional Telescope runtime.
local api = vim.api
local telescope = require "telescope"
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/subfolder", "p")
vim.fn.writefile({ "sample" }, root .. "/sample.txt")
vim.fn.writefile({ "inner" }, root .. "/subfolder/nested.txt")
local original = api.nvim_get_current_win()
local function exercise()
  local defaults = { use_fd = false, git_status = false, initial_mode = "normal", previewer = false }
  telescope.setup({ extensions = { file_browser = defaults } })
  local ext = telescope.load_extension("file_browser")
  ext.file_browser(vim.tbl_extend("force", defaults, {
    path = root, cwd = root, select_buffer = true, default_text = "subfolder",
  }))
  local s = {prompt=api.nvim_get_current_buf()}
  local p = assert(require("telescope.actions.state").get_current_picker(s.prompt),"no browser session")
  local actions = require "telescope.actions"
  local fb = require "telescope._extensions.file_browser.actions"
  local function wait_for(label, pred)
    local ok = vim.wait(3500, function() return p.error or pred() end, 5)
    assert(ok and not p.error, p.error or label)
  end
  local function selected(name)
    local entry = p:get_selection()
    return entry and entry.value:find(name, 1, true)
  end
  wait_for("subdirectory", function() return selected("subfolder") end)
  actions.select_default(s.prompt)
  wait_for("nested listing", function()
    return p.finder.path == root .. "/subfolder" and p:_get_prompt() == "" and p.manager:num_results() == 2
  end)
  p:set_prompt("nested")
  wait_for("child file", function() return selected("nested.txt") end)
  fb.goto_parent_dir(s.prompt)
  wait_for("restored folder selection", function()
    return p.finder.path == root and p.manager:num_results() == 3 and p:_get_prompt() == "" and selected("subfolder")
  end)
  fb.select_all(s.prompt)
  assert(#p:get_multi_selection() == 2, "select_all must omit the parent directory")
  fb.toggle_all(s.prompt)
  assert(#p:get_multi_selection() == 0, "toggle_all")
  for _, action in ipairs({ fb.sort_by_size, fb.sort_by_date }) do
    local previous = p.manager
    action(s.prompt)
    wait_for("manager replacement", function()
      return p.manager ~= previous and p.manager:num_results() == 3 and p:get_selection() == p.manager:get_entry(1)
    end)
  end
  p:set_prompt("sample")
  wait_for("sample result", function() return selected("sample.txt") end)
  actions.select_default(s.prompt)
  assert(vim.wait(3000, function() return api.nvim_buf_get_name(0) == root .. "/sample.txt" end, 5))
  assert(api.nvim_get_current_win() == original)
end
local ok, err = xpcall(exercise, debug.traceback)
vim.fn.delete(root, "rf")
assert(ok, err)
print("PASS: unchanged file browser navigates folders, restores selection, toggles all, reorders and opens files")
