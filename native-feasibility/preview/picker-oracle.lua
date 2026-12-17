-- The host and the reference must not share state, loaded Lua modules or
-- syntax caches. Use the same on-disk content and compare the real windows.
local api, root = vim.api, assert(vim.env.PREVIEW_RUNTIME)
local which, repo = arg[1], arg[2]
if not which then
  local tmp = vim.fn.tempname()
  local dir = tmp .. "/project"
  vim.fn.mkdir(dir .. "/doc", "p")
  local lines = {}
  for i = 1, 64 do lines[i] = ("-- source row %02d"):format(i) end
  lines[28] = "local needle = 234"
  vim.fn.writefile(lines, dir .. "/alpha.lua")
  vim.fn.writefile({ "alpha\talpha.lua\t/^local needle = 234$/;\"\tf\tline:28" }, dir .. "/tags")
  vim.fn.writefile({ "Reference", "Second line", "*FixtureTag*  Body", "Last line" }, dir .. "/doc/fixture.txt")
  vim.fn.writefile({ "FixtureTag\tfixture.txt\t/*FixtureTag*" }, dir .. "/doc/tags")
  local function collect(mode)
    local cmd = { vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l",
      assert(vim.env.PREVIEW_SUITE) .. "/picker-oracle.lua", mode, dir }
    local proc = vim.system(cmd, { cwd = dir, text = true, timeout = 45000 }):wait()
    assert(proc.code == 0 and proc.signal == 0, mode .. ": " .. proc.stderr .. proc.stdout)
    return vim.json.decode(vim.fn.readfile(tmp .. "/" .. mode .. ".json")[1])
  end
  local function run()
    local expected, actual = collect("upstream"), collect("native")
    local failures, keys = {}, vim.tbl_keys(expected)
    table.sort(keys)
    for _, k in ipairs(keys) do
      if not vim.deep_equal(expected[k], actual[k]) then
        failures[#failures + 1] = k .. ": " .. vim.inspect({ expected[k], actual[k] }):sub(1, 250)
      end
    end
    assert(#failures == 0, #failures .. " preview trace differences:\n" .. table.concat(failures, "\n"))
    assert(#keys == vim.tbl_count(actual) and #keys >= 107)
    print(("PASS: %d isolated upstream preview observations"):format(#keys))
  end
  local ok, err = xpcall(run, debug.traceback)
  vim.fn.delete(tmp, "rf")
  assert(ok, err)
  return
end
if which == "upstream" then
  vim.opt.runtimepath:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(vim.env.UPSTREAM_DIR))
else
  vim.opt.runtimepath:prepend(root)
  if vim.env.PREVIEW_PICKER then vim.opt.runtimepath:prepend(vim.env.PREVIEW_PICKER) end
  if vim.env.PREVIEW_DEV then vim.opt.runtimepath:prepend(vim.env.PREVIEW_DEV) end
  assert(not pcall(require, "plenary.async"))
end
vim.opt.runtimepath:prepend(repo)
vim.o.columns, vim.o.lines = 160, 50
vim.cmd.runtime("plugin/telescope.lua")
require("telescope").setup({ defaults = {
  history = false, sorting_strategy = "ascending", initial_mode = "normal", disable_devicons = true,
  preview = { treesitter = false },
} })
local trace = {}
local actions, state = require("telescope.actions"), require("telescope.actions.state")
local builtin, global = require("telescope.builtin"), require("telescope.state")
local file = repo .. "/alpha.lua"
api.nvim_cmd({ cmd = "edit", args = { file } }, {})
local source, origin = api.nvim_get_current_buf(), api.nvim_get_current_win()
api.nvim_win_set_cursor(origin, { 28, 6 })
local loc = { bufnr = source, lnum = 28, col = 7, end_lnum = 28, end_col = 13, text = "needle" }
vim.fn.setqflist({}, " ", { title = "Highlights", items = { loc } })
vim.fn.setloclist(0, {}, " ", { title = "Local references", items = { loc } })
local diagnostics = api.nvim_create_namespace("telescope.preview.fixture")
vim.diagnostic.set(diagnostics, source, {
  { lnum = 27, col = 6, end_lnum = 27, end_col = 12, severity = vim.diagnostic.severity.WARN, message = "needle" },
})
local function capture(name, opts, suffix)
  local key = name .. (suffix or "")
  local selected
  opts = vim.tbl_extend("force", { cwd = repo, start_insert = false }, opts or {})
  assert(select("#", builtin[name](opts)) == 0, name)
  local prompt = api.nvim_get_current_buf()
  local p = state.get_current_picker(prompt)
  assert(p, key .. " did not open")
  local function ready()
    if not (p:get_selection() and p:get_selection() == state.get_selected_entry()) then return false end
    selected = p:get_selection()
    local status = global.get_status(prompt)
    local preview = status.layout and status.layout.preview
    if not preview or not api.nvim_win_is_valid(preview.winid) then return false end
    local b = api.nvim_win_get_buf(preview.winid)
    return api.nvim_buf_line_count(b) > 1 or api.nvim_buf_get_lines(b, 0, 1, false)[1] ~= ""
  end
  assert(vim.wait(4500, ready, 5), key .. " missing preview " .. vim.inspect(selected):sub(1, 200))
  vim.wait(35, function() return false end, 5)
  local win = global.get_status(prompt).layout.preview.winid
  local buf = api.nvim_win_get_buf(win)
  local content = api.nvim_buf_get_lines(buf, 0, -1, false)
  trace[key .. "/bytes"] = vim.fn.sha256(table.concat(content, "\n"))
  trace[key .. "/height"] = #content
  trace[key .. "/first"] = content[1]
  trace[key .. "/cursor"] = api.nvim_win_get_cursor(win)
  if suffix == "-end" then
    -- A cursor-only update keeps the last match at the edge of the window;
    -- a centered preview leaves blank rows below a match near EOF.
    trace[key .. "/window_highlight"] = vim.wo[win].winhighlight
    trace[key .. "/view"] = api.nvim_win_call(win, function()
      return { vim.fn.line("w0"), vim.fn.winline(), api.nvim_win_get_height(0) }
    end)
  end
  trace[key .. "/title"] = p.preview_title or ""
  trace[key .. "/syntax"] = vim.bo[buf].syntax
  local marks = {}
  for _, ext in ipairs(api.nvim_buf_get_extmarks(buf, -1, 0, -1, { details = true })) do
    local info = ext[4]
    if info.hl_group == "TelescopePreviewLine" then
      marks[#marks + 1] = { ext[2], ext[3], info.end_row, info.end_col }
    end
  end
  trace[key .. "/line_spans"] = marks
  assert(api.nvim_get_current_buf() == prompt, key .. " stole focus")
  actions.close(prompt)
  assert(api.nvim_get_current_win() == origin and api.nvim_get_current_buf() == source)
  vim.wait(15, function() return false end, 5)
end
capture("find_files", { default_text = "alpha.lua" })
capture("find_files", { default_text = "alpha.lua", dynamic_preview_title = true }, "-dynamic")
require("telescope.config").values.dynamic_preview_title = true
capture("find_files", { default_text = "alpha.lua" }, "-global-title")
require("telescope.config").values.dynamic_preview_title = false
capture("grep_string", { search = "local needle", search_dirs = { file } })
capture("live_grep", { default_text = "local needle", search_dirs = { file } })
capture("current_buffer_fuzzy_find", { default_text = "needle" })
capture("current_buffer_fuzzy_find", { default_text = "source row 64" }, "-end")
capture("buffers")
capture("quickfix")
capture("loclist")
capture("quickfixhistory")
capture("diagnostics", { bufnr = source })
capture("tags", { default_text = "alpha" })
capture("current_buffer_tags", { default_text = "alpha" })
capture("help_tags", { default_text = "FixtureTag", lang = "en" })
vim.fn.writefile({ vim.json.encode(trace) }, vim.fs.dirname(repo) .. "/" .. which .. ".json")
