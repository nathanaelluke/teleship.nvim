-- Exercise public Git builtins in two fresh editor processes. Both use the
-- same disposable repository but do not share a runtime or package cache.
local api, root = vim.api, assert(vim.env.PREVIEW_RUNTIME)
local variant, directory = arg[1], arg[2]
if not variant then
  local tmp = vim.fn.tempname()
  local repo = tmp .. "/repository"
  vim.fn.mkdir(repo .. "/nested", "p")
  for _, name in ipairs({ "GIT_DIR", "GIT_COMMON_DIR", "GIT_INDEX_FILE", "GIT_WORK_TREE",
    "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS" }) do
    vim.env[name] = nil
  end
  vim.env.TZ = "UTC"
  vim.env.GIT_CONFIG_GLOBAL, vim.env.GIT_CONFIG_NOSYSTEM = "/dev/null", "1"
  vim.env.GIT_AUTHOR_NAME, vim.env.GIT_COMMITTER_NAME = "A. O'Brien", "A. O'Brien"
  vim.env.GIT_AUTHOR_EMAIL, vim.env.GIT_COMMITTER_EMAIL = "example@example.invalid", "example@example.invalid"
  vim.env.GIT_AUTHOR_DATE, vim.env.GIT_COMMITTER_DATE = "2002-10-12T11:22:33Z", "2002-10-12T11:22:33Z"
  local function git(...)
    local argv = { "git" }
    vim.list_extend(argv, { ... })
    local result = vim.system(argv, { cwd = repo }):wait()
    assert(result.code == 0, result.stderr)
    return result.stdout
  end
  local function fixture()
    git("init", "-q", "-b", "main")
    vim.fn.writefile({ "first line", "second line" }, repo .. "/nested/script.lua")
    vim.fn.writefile({ "ordinary" }, repo .. "/a file.txt")
    git("add", "--", "nested/script.lua", "a file.txt")
    git("commit", "-qm", "initial")
    git("branch", "feature/old")
    git("update-ref", "refs/remotes/test/demo", "HEAD")
    vim.fn.writefile({ "updated line", "second line" }, repo .. "/nested/script.lua")
    git("add", "--", "nested/script.lua")
    git("commit", "-qm", "new value: β")
    vim.fn.writefile({ "stashed" }, repo .. "/a file.txt")
    git("stash", "push", "-q", "-m", "temporary: entry")
    vim.fn.writefile({ "pending" }, repo .. "/a file.txt")
    vim.fn.writefile({ "untracked" }, repo .. "/new.txt")
    vim.fn.writefile({ "staged" }, repo .. "/added.txt")
    vim.fn.writefile({ "staged line", "second line" }, repo .. "/nested/script.lua")
    git("add", "--", "added.txt", "nested/script.lua")
  end
  local function collect(kind)
    local cmd = { vim.v.progpath, "--headless", "-u", "NONE", "-i", "NONE", "-l",
      assert(vim.env.PREVIEW_SUITE) .. "/git-oracle.lua", kind, tmp }
    local proc = vim.system(cmd, { cwd = repo, text = true, timeout = 40000 }):wait()
    assert(proc.code == 0 and proc.signal == 0, kind .. ": " .. proc.stderr .. proc.stdout)
    return vim.json.decode(vim.fn.readfile(tmp .. "/" .. kind .. ".json")[1])
  end
  local function run()
    fixture()
    local state = git("status", "--porcelain", "-z")
    local expected, actual = collect("upstream"), collect("native")
    assert(git("status", "--porcelain", "-z") == state, "browsing Git changed the index or worktree")
    local mismatches = {}
    local keys = vim.tbl_keys(expected)
    table.sort(keys)
    for _, key in ipairs(keys) do
      if not vim.deep_equal(expected[key], actual[key]) then
        mismatches[#mismatches + 1] = key .. ": " .. vim.inspect({ expected[key], actual[key] }):sub(1, 380)
      end
    end
    assert(#mismatches == 0, #mismatches .. " Git trace mismatches:\n" .. table.concat(mismatches, "\n"))
    assert(#keys == vim.tbl_count(actual) and #keys >= 179)
    print(("PASS: %d isolated upstream Git picker observations"):format(#keys))
  end
  local ok, failure = xpcall(run, debug.traceback)
  vim.fn.delete(tmp, "rf")
  assert(ok, failure)
  return
end

if variant == "upstream" then
  vim.opt.runtimepath:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(vim.env.UPSTREAM_DIR))
else
  vim.opt.runtimepath:prepend(root)
  if vim.env.PREVIEW_PICKER then vim.opt.runtimepath:prepend(vim.env.PREVIEW_PICKER) end
  if vim.env.PREVIEW_DEV then vim.opt.runtimepath:prepend(vim.env.PREVIEW_DEV) end
  assert(not pcall(require, "plenary.async"))
end
vim.o.columns, vim.o.lines = 160, 48
vim.cmd.runtime("plugin/telescope.lua")
require("telescope").setup({ defaults = {
  sorting_strategy = "ascending", initial_mode = "normal", history = false,
  selection_caret = "> ", entry_prefix = "  ", disable_devicons = true,
} })
local state, actions = require("telescope.actions.state"), require("telescope.actions")
local builtin = require(variant == "native" and vim.env.GIT_MODULE or "telescope.builtin")
if variant == "upstream" or not vim.env.GIT_MODULE then
  -- Stock's raw sources are distinct from the public configuration wrappers.
  local direct = require("telescope.builtin.__git")
  for _, key in ipairs({"files","commits","bcommits","bcommits_range","branches","status","stash"}) do
    assert(type(direct[key]) == "function" and not rawequal(direct[key], builtin["git_" .. key]),key)
    if variant == "native" then assert(debug.getinfo(direct[key],"S").what=="C") end
  end
end
local trace = {}
local repo = directory .. "/repository"
local file = repo .. "/nested/script.lua"
api.nvim_cmd({ cmd = "edit", args = { file } }, {})
local function capture(name, count, extra, suffix)
  local id = name .. (suffix or "")
  local opts = vim.tbl_extend("force", { cwd = repo, start_insert = false }, extra or {})
  local results = select("#", builtin[name](opts))
  if variant ~= "native" or not vim.env.GIT_MODULE then assert(results == 0, name) end
  local prompt = api.nvim_get_current_buf()
  local picker = state.get_current_picker(prompt)
  assert(picker, id .. " did not return a picker")
  local function size()
    if picker.manager then return picker.manager:num_results() end
    return 0
  end
  assert(vim.wait(5000, function() return size() >= count and picker:get_selection() and state.get_selected_entry() == picker:get_selection() end, 5),
    id .. ": expected " .. count .. " rows; got " .. size())
  local win = picker.results_win
  local rows = api.nvim_buf_get_lines(api.nvim_win_get_buf(win), 0, count, false)
  trace[id .. "/title"] = picker.prompt_title
  trace[id .. "/rows"] = rows
  trace[id .. "/count"] = size()
  local function preview()
    local status = require("telescope.state").get_status(prompt)
    local preview = status and status.layout and status.layout.preview
    local win = preview and preview.winid
    if not win or not api.nvim_win_is_valid(win) then return end
    local buf = api.nvim_win_get_buf(win)
    local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
    if #lines == 0 or (#lines == 1 and lines[1] == "") then return end
    return lines, win
  end
  assert(vim.wait(5000, function() return preview() ~= nil end, 5), id .. ": missing preview")
  local lines, pwin = preview()
  trace[id .. "/preview"] = lines
  trace[id .. "/preview_cursor"] = api.nvim_win_get_cursor(pwin)
  trace[id .. "/preview_title"] = picker.preview_title
  if name:find("commits", 1, true) then
    for i = 2, 4 do
      actions.cycle_previewers_next(prompt)
      assert(vim.wait(5000, function()
        local now = preview()
        return now and not vim.deep_equal(now, lines) and picker.current_previewer_index == i
      end, 5), id .. ": missing preview " .. i)
      lines, pwin = preview()
      trace[id .. "/preview-" .. i] = lines
      trace[id .. "/preview_cursor-" .. i] = api.nvim_win_get_cursor(pwin)
      trace[id .. "/preview_title-" .. i] = picker.preview_title
    end
  end
  for i = 1, count do
    if i > 1 then actions.move_selection_next(prompt) end
    local e = assert(state.get_selected_entry())
    for _, field in ipairs({ "value", "ordinal", "msg", "head", "refname", "name", "authorname", "upstream",
      "committerdate", "status", "current_file", "branch_name", "commit_info", "filename", "path" }) do
      if e[field] ~= nil then trace[id .. "/" .. i .. "/" .. field] = e[field] end
    end
  end
  actions.close(prompt)
  vim.wait(10, function() return false end, 2)
end
capture("git_commits", 2)
capture("git_bcommits", 2)
capture("git_bcommits_range", 2, { from = 1, to = 1 })
capture("git_branches", 3)
capture("git_branches", 2, { show_remote_tracking_branches = false }, "-local")
capture("git_status", 4)
capture("git_files", 3)
capture("git_stash", 1)
capture("git_stash", 1, { show_branch = false }, "-hidden")
vim.fn.writefile({ vim.json.encode(trace) }, directory .. "/" .. variant .. ".json")
