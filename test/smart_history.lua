-- Exercise unmodified public extension and actual sqlite.lua from two fresh
-- editor processes. No upstream telescope, Plenary, or local Lua shim on rtp.
local root = assert(vim.env.SHIP_FINDER_NATIVE)
local ext = assert(vim.env.TELESCOPE_NATIVE_EXTENSIONS)
local native = assert(vim.env.TELESCOPE_NATIVE_AGGREGATE)
vim.opt.rtp:prepend(native)
vim.opt.rtp:prepend(root)
vim.opt.rtp:append(ext .. "/sqlite.lua")
vim.opt.rtp:append(ext .. "/telescope-smart-history.nvim")
local fixture = vim.env.SHIP_HISTORY_FIXTURE
if not fixture then
  fixture = vim.fn.tempname()
  vim.fn.mkdir(fixture.."/A", "p")
  vim.fn.mkdir(fixture.."/B", "p")
  local script = debug.getinfo(1, "S").source:sub(2)
  local ok, err = xpcall(function()
    for _, stage in ipairs({"write", "reopen"}) do
      local result = vim.system({vim.v.progpath, "--headless", "-i", "NONE", "-u", "NONE", "--noplugin",
         "-l", script, stage}, {env = {SHIP_HISTORY_FIXTURE=fixture}, timeout=12000, text=true}):wait()
      assert(result.code == 0, vim.inspect(result))
      local db = assert(io.open(fixture .. "/h.sqlite3","rb"))
      assert(db:read(16) == "SQLite format 3\0")
      db:close()
    end
  end, debug.traceback)
  vim.fn.delete(fixture, "rf")
  assert(ok, err)
  print("PASS: native history with unchanged telescope-smart-history + sqlite.lua, two Neovim processes, cwd/picker scoping, limits, duplicate and draft handling")
  return
end
local telescope = require("telescope")
telescope.setup({ defaults = { history = { path = fixture .. "/h.sqlite3", limit = 3, cycle_wrap = false } } })
telescope.load_extension("smart_history")
local state = require("telescope.actions.state")
local history = state.get_current_history()
assert(history.enabled and history.db and history.data, "no SQLite-backed history configured")
assert(history.path == fixture.."/h.sqlite3")
for _, fn in ipairs({history.get_prev, history.append, state.get_current_history, telescope.setup, require("telescope.utils").path_expand}) do
  assert(debug.getinfo(fn).what == "C", "non-native Telescope binding")
end
local function picker(title, cwd) return { prompt_title=title, cwd=fixture.."/"..cwd } end
local a, b, c = picker("Files","A"), picker("Files","B"), picker("Grep","A")
if arg[1] == "write" then
  for _, term in ipairs({"discarded","one","two","three μ","three μ",""}) do history:append(term, a) end
  history:append("second project",b)
  history:append("other picker",c)
else
  assert(arg[1] == "reopen")
  local function replay(p, expected)
    history:reset()
    for _, term in ipairs(expected) do assert(history:get_prev("",p) == term) end
    assert(history:get_prev("",p) == nil)
    for n=#expected-1,1,-1 do assert(history:get_next("",p)==expected[n]) end
    assert(history:get_next("",p) == nil)
  end
  replay(a,{"three μ","two","one"})
  replay(b,{"second project"})
  replay(c,{"other picker"})
  replay(picker("Grep","B"),{})
  history:reset()
  assert(history:get_prev("draft",c)=="other picker")
  assert(history:get_next("",c)=="draft")
end
