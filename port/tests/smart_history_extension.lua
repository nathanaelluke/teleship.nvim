-- Exercise the unmodified telescope-smart-history and sqlite.lua in two
-- different Neovim processes. Never use a real user's history directory.
local api = vim.api
local root = vim.env.TELESCOPE_SMART_HISTORY_FIXTURE
if not root then
  root = vim.fn.tempname()
  vim.fn.mkdir(root .. "/A", "p")
  vim.fn.mkdir(root .. "/B", "p")
  vim.fn.writefile({ "item" }, root .. "/item.txt")
  local script = debug.getinfo(1, "S").source:sub(2)
  local function lifecycle()
    for _, phase in ipairs({ "write", "reopen" }) do
      local result = vim.system({ vim.v.progpath, "--headless", "-i", "NONE", "-u", "NONE",
        "--cmd", "lua vim.opt.runtimepath=vim.json.decode(vim.env.TELESCOPE_TEST_RTP)",
        "-l", script, phase }, {
        env = { TELESCOPE_SMART_HISTORY_FIXTURE = root, TELESCOPE_TEST_RTP = vim.json.encode(vim.opt.runtimepath:get()) },
        text = true, timeout = 12000,
      }):wait()
      assert(result.code == 0, ("history %s failed (%d) %s %s"):format(phase, result.code, result.stdout, result.stderr))
      local db = assert(io.open(root .. "/history.sqlite3", "rb"))
      local header = db:read(16)
      db:close()
      assert(header == "SQLite format 3\0", "not a SQLite database; possible flat-file fallback")
    end
  end
  local ok, err = xpcall(lifecycle, debug.traceback)
  vim.fn.delete(root, "rf")
  assert(ok, err)
  print("PASS: unmodified smart-history + SQLite persists and reopens across Neovim processes, limits, picker and cwd scope")
  return
end

local telescope = require "telescope"
telescope.setup({ defaults = { history = { path = root .. "/history.sqlite3", limit = 3, cycle_wrap = false } } })
telescope.load_extension("smart_history")
local state = require "telescope.actions.state"
local actions = require "telescope.actions"
local pickers = require "telescope.pickers"
local finders = require "telescope.finders"
local history = state.get_current_history()
assert(history.enabled and history.db and history.data, "extension fell back to simple history")
assert(history.path == root .. "/history.sqlite3", "wrong history path")
local function picker(name, project, text)
  local p = pickers.new({ prompt_title = name, cwd = root .. "/" .. project,
    initial_mode = "normal", cache_picker = false, previewer = false,
    default_text = text, finder = finders.new_table({ root .. "/item.txt" }),
  })
  p:find()
  assert(vim.wait(2000, function() return p.error or (p:get_selection() and state.get_current_line() == text) end, 3),
    "prompt not ready")
  assert(not p.error, p.error)
  return p
end
if arg[1] == "write" then
  local function accept(name, project, text)
    local p = picker(name, project, text)
    actions.select_default(p.prompt_bufnr)
    assert(vim.wait(1000, function() return not api.nvim_buf_is_valid(p.prompt_bufnr) end, 5), "select did not close")
  end
  for _, term in ipairs({ "discarded", "one", "two", "three μ", "three μ", "" }) do accept("Files", "A", term) end
  accept("Files", "B", "second project")
  accept("Grep", "A", "other picker")
  return
end
assert(arg[1] == "reopen")
local function replay(name, project, expected)
  local p = picker(name, project, "")
  local function step(direction, target)
    actions["cycle_history_" .. direction](p.prompt_bufnr)
    assert(vim.wait(1500, function()
      return p:_get_prompt() == target and state.get_current_line() == target
    end, 3), ("%s/%s %s: expected %q got %q"):format(name, project, direction, target, p:_get_prompt()))
  end
  for _, term in ipairs(expected) do step("prev", term) end
  step("prev", expected[#expected] or "")
  for i = #expected - 1, 1, -1 do step("next", expected[i]) end
  step("next", "")
  actions.close(p.prompt_bufnr)
end
replay("Files", "A", { "three μ", "two", "one" })
replay("Grep", "A", { "other picker" })
replay("Files", "B", { "second project" })
replay("Grep", "B", {})
