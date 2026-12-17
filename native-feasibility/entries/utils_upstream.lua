vim.opt.rtp:prepend(assert(vim.env.ENTRY_RUNTIME))
vim.env.UPSTREAM_DIR=vim.env.UPSTREAM_DIR or vim.fn.getcwd()..'/upstream'
vim.env.PLENARY_DIR=vim.env.PLENARY_DIR or vim.fn.getcwd()..'/plenary'
local root = assert(vim.env.UPSTREAM_DIR)
local api = vim.api
local u = require "telescope.utils"
local display = require "telescope.pickers.entry_display"
assert(vim.fn.globpath(vim.o.runtimepath, "lua/plenary/path.lua") == "", "standalone check must not preload Plenary")
assert(vim.fn.globpath(vim.o.runtimepath, root .. "/lua/telescope/utils.lua") == "")
assert(u.cycle(-3, 5) == 2 and u.cycle(0, 5) == 5)
assert(u.get_lazy_default(false, function() error("not lazy") end) == false)
assert(u.get_lazy_default(nil, function(v) return v end, 17) == 17)
local many = string.rep("abc ", 12000) .. "last"
local split = u.max_split(many, " ")
assert(#split == 12001 and split[12001] == "last")
local two = u.max_split(many, " ", 1)
assert(two[1] == "abc" and two[2] == many:sub(5))
assert(not pcall(u.max_split, "test", ""))
local marker = {}
assert(u.repeated_table(3, marker)[2] == marker)
local first, item = u.list_find(function(x) return x.id == 4 end, { { id = 1 }, { id = 4 } })
assert(first == 2 and item.id == 4)
assert(vim.deep_equal(u.flatten({ 1, { 2, 3 }, 4 }), { 1, 2, 3, 4 }))
assert(vim.deep_equal(u.reverse_table({ 1, 2, 3 }), { 3, 2, 1 }))
local dst, src = { { { 0, 1 }, "A" } }, { { { 1, 4 }, "B" } }
assert(u.merge_styles(dst, src, 3) == dst and dst[2] == src[1] and dst[2][1][2] == 7)
assert(vim.deep_equal(u.__git_command({ "status" }, { gitdir = "/foo", toplevel = "/bar" }),
                      { "git", "--git-dir", "/foo", "--work-tree", "/bar", "status" }))
local called = 0
local callable = u.make_default_callable(function(opts) return function() called = called + opts.a end end, { a = 1 })
callable()
callable.new({ a = 3 })()
assert(called == 4)
local log = {}
local original = vim.notify
vim.notify = function(value, level) log[#log + 1] = { value, level } end
u.__warn_no_selection("sample")
assert(log[1][1] == "[telescope.sample]: Nothing currently selected" and log[1][2] == vim.log.levels.WARN)
assert(vim.tbl_isempty(u.filter_symbols({ { kind = "File" } }, { symbols = "Class" })))
assert(log[2][2] == vim.log.levels.WARN)
assert(vim.tbl_isempty(u.filter_symbols({}, { symbols = {}, ignore_symbols = {} })))
assert(log[3][2] == vim.log.levels.ERROR)
vim.notify = original
local buf = api.nvim_create_buf(false, true)
local win = api.nvim_open_win(buf, false, { relative = "editor", width = 16, height = 3, row = 1, col = 1 })
local other = api.nvim_create_buf(false, true)
local report, ignored = vim.o.report, vim.o.eventignore
u.win_set_buf_noautocmd(win, other)
assert(api.nvim_win_get_buf(win) == other and vim.o.eventignore == ignored)
assert(not pcall(u.win_set_buf_noautocmd, 12345678, buf) and vim.o.eventignore == ignored)
u.win_delete("scratch", win, true, true)
assert(not api.nvim_win_is_valid(win) and not api.nvim_buf_is_valid(other))
u.buf_delete(buf)
assert(not api.nvim_buf_is_valid(buf) and vim.o.report == report)
assert(not u.job_is_running(nil))
local chan = vim.fn.jobstart({ "cat" })
assert(u.job_is_running(chan))
vim.fn.chanclose(chan, "stdin")
assert(vim.fn.jobwait({ chan }, 1000)[1] == 0)
assert(not u.job_is_running(chan))
local out, code, err = u.get_os_command_output({ "sh", "-c", 'printf "a\\nb\\n";printf "c\\n" >&2; exit 4' })
assert(vim.deep_equal({ out, code, err }, { { "a", "b" }, 4, { "c" } }))
assert(u.path_expand([[foo\path//bar/]]) == [[foo\path/bar]])
-- Plenary provides only luassert and path construction for these original
-- tests. The implementations under test have already loaded without it.
vim.opt.runtimepath:append(assert(vim.env.PLENARY_DIR))
local n = 0
local env = setmetatable({
  assert = require("luassert"),
  describe = function(_, f) f() end,
  it = function(name, f)
    local ok, err = pcall(f)
    assert(ok, name .. ": " .. tostring(err))
    n = n + 1
  end,
}, { __index = _G })
for _, spec in ipairs({ "utils_spec", "entry_display_spec" }) do
  local fn = assert(loadfile(root .. "/lua/tests/automated/" .. spec .. ".lua"))
  setfenv(fn, env)()
end
assert(n >= 82 and require("telescope.pickers.entry_display") == display)
print(("PASS: standalone utilities and %d unmodified upstream utility/display cases"):format(n))
