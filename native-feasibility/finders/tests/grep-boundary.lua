-- Stock-visible search source scope, relative paths, and characterwise Visual
-- selection. Run in a clean Neovim with the native runtime as its only plugin.
local api, fn = vim.api, vim.fn
local builtin = require("telescope.builtin")
local state = require("telescope.actions.state")
local data = fn.tempname()
local nested = "scope | π"
local name = nested .. "/- open.txt"
fn.mkdir(data .. "/" .. nested, "p")
fn.writefile({ "needle in listed source" }, data .. "/" .. name)
fn.writefile({ "needle but unlisted", "xalpha betaz together", "beta alpha reversed", "override only" }, data .. "/other.txt")
api.nvim_set_current_dir(data)
require("telescope").setup({ defaults = { cache_picker = false, initial_mode = "normal" } })
local argv, original = {}, vim.system
vim.system = function(args, ...)
  argv[#argv + 1] = vim.deepcopy(args)
  return original(args, ...)
end
local function open(name, opts)
  opts = vim.tbl_extend("force", { cwd = data .. "/", previewer = false, cache_picker = false, initial_mode = "normal" }, opts)
  assert(select("#", builtin[name](opts)) == 0)
  local picker = assert(state.get_current_picker(api.nvim_get_current_buf()))
  assert(vim.wait(7000, function() return picker._complete or picker.error end, 2))
  assert(not picker.error, vim.inspect(picker.error))
  local rows = {}
  for entry in picker.manager:iter() do rows[#rows + 1] = { entry.filename, entry.lnum, entry.text } end
  picker:close()
  return rows
end
local function eq(a, b)
  assert(vim.deep_equal(a, b), vim.inspect(a) .. " ~= " .. vim.inspect(b))
end
local function verify()
  for _, opts in ipairs({
    { kind = "live_grep", default_text = "needle" },
    { kind = "grep_string", search = "needle" },
  }) do
    opts.grep_open_files = true
    eq(open(opts.kind, opts), {})
  end
  eq(argv, {})
  api.nvim_cmd({ cmd = "edit", args = { data .. "/" .. name }, magic = { file = false, bar = false } }, {})
  local other = fn.bufadd(data .. "/other.txt")
  vim.bo[other].buflisted = false
  for _, opts in ipairs({
    { kind = "live_grep", default_text = "needle" },
    { kind = "grep_string", search = "needle" },
  }) do
    opts.grep_open_files = true
    eq(open(opts.kind, opts), { { name, 1, "needle in listed source" } })
    eq(argv[#argv][#argv[#argv]], name)
  end
  api.nvim_buf_set_lines(0, 0, -1, false, { "alpha beta" })
  fn.setreg("v", { "preserved", "linewise" }, "V")
  local before = fn.getreginfo("v")
  local function visual()
    api.nvim_win_set_cursor(0, { 1, 0 })
    vim.cmd("normal! v9l")
    assert(fn.mode() == "v")
  end
  visual()
  eq(open("grep_string", { word_match = "-w" }), { { "other.txt", 2, "xalpha betaz together" } })
  assert(not vim.tbl_contains(argv[#argv], "-w"), "word_match is disabled for visual selection")
  assert(vim.deep_equal(fn.getreginfo("v").regcontents, before.regcontents) and fn.getregtype("v") == "V")
  visual()
  eq(open("grep_string", { search = "override" }), { { "other.txt", 4, "override only" } })
end
local ok, err = xpcall(verify, debug.traceback)
vim.system = original
vim.cmd("enew!")
fn.delete(data, "rf")
assert(ok, err)
print("PASS: visual grep selection/registers; named, unnamed and unlisted scope; relative open-file argv and rows")
