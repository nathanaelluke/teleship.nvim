-- Errors must leave the editor usable. check.sh sets SHIP_GC=stress, so Ship
-- collects on every allocation and a bad frame crashes here, not later.
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
vim.fn.writefile({ "local x = 1" }, dir .. "/a.lua")
vim.cmd.cd(dir)
vim.o.columns, vim.o.lines = 160, 50
vim.o.swapfile = false
local telescope = require("telescope")
local actions = require("telescope.actions")
local state = require("telescope.actions.state")
local builtin = require("telescope.builtin")
telescope.setup({})

local function collect()
  assert(#require("telescope.algos.fzy").positions("abc", "xaybzc") > 0)
end
local function open()
  builtin.find_files({ find_command = { "ls" } })
  assert(vim.wait(5000, function() return state.get_selected_entry() ~= nil end, 5), "no selection")
  return vim.api.nvim_get_current_buf()
end

-- Closing twice is an ordinary Lua error, like upstream.
local bufnr = open()
actions.close(bufnr)
local ok, err = pcall(actions.close, bufnr)
assert(not ok and tostring(err):find("attempt to index", 1, true), err)
collect()

-- The original error value survives, whoever catches it.
local thrown = {}
local hostile = setmetatable({}, { __index = function() error(thrown) end })
ok, err = pcall(require("telescope.pickers.multi").add, hostile, 1)
assert(not ok and err == thrown)
collect()
local co = coroutine.create(function() require("telescope.pickers.multi").add(hostile, 1) end)
ok, err = coroutine.resume(co)
assert(not ok and err == thrown)
collect()

-- A metamethod may call back into Ship while the outer call is still live.
local lookups = 0
local nested = setmetatable({}, { __index = function()
  lookups = lookups + 1
  pcall(actions.close, 9999)
  collect()
end })
builtin.find_files(nested)
vim.wait(50)
local picker = state.get_current_picker(vim.api.nvim_get_current_buf())
assert(picker and lookups > 0, "expected a picker and metatable lookups")
actions.close(picker.prompt_bufnr)

-- Every public function takes bad arguments without taking Neovim down.
-- Skip what quits the process, and big lists that take minutes in stress mode.
local skip = { run = true, _run = true, planets = true, help_tags = true, help = true, vim_options = true, repeated_table = true }
vim.fn.input = function() return "" end
vim.fn.confirm = function() return 0 end
vim.ui.input = function(_, done) done(nil) end
local boom = function() error("boom") end
local values = {
  {}, { nil, nil }, { 1, 2 }, { "a.lua", "b" }, { {}, {}, {} }, { true, boom }, { 9999, 1, 1 }, { boom, boom, boom },
  { setmetatable({}, { __index = boom }), 1, {} }, { {}, setmetatable({}, { __index = boom, __newindex = boom }) },
  { setmetatable({}, { __newindex = boom }), 1, 1 }, { { value = "a", ordinal = "a", display = "a" }, 0 / 0, "\255\0x" },
  { 2 ^ 31, 2 ^ 31 }, { {}, 2 ^ 31 }, { -2 ^ 63, math.huge },
}
local notify = vim.notify
vim.notify = function() end
local calls = 0
for name in io.lines(vim.env.TELESCOPE_TEST_SOURCE .. "/modules.manifest") do
  local module = require((name:gsub("/", ".")))
  if type(module) == "table" and not name:find("testharness", 1, true) then
    local keys = {}
    for key, value in pairs(module) do
      if type(key) == "string" and vim.is_callable(value) and not skip[key] then keys[#keys + 1] = key end
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
      for _, args in ipairs(values) do
        pcall(function() module[key](unpack(args, 1, 4)) end)
        calls = calls + 1
      end
      collect()
    end
    vim.wait(0)
  end
end
vim.notify = notify
assert(calls > 5000, calls)
io.write("\nPASS: " .. calls .. " calls with bad arguments raise without corrupting the collector\n")
vim.cmd("qa!")
