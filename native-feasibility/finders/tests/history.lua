local source = assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/"
local root = assert(vim.env.SHIP_FINDER_NATIVE)
local module_path = root .. "/lua/telescope/actions/history.so"
package.preload["telescope.actions.history"] = assert(package.loadlib(module_path, "luaopen_telescope_actions_history"))
local reference = assert(loadfile(source .. "actions/history.lua"))()
local history = require("telescope.actions.history")
assert(debug.getinfo(history.new).what == "C")
local config = require("telescope.config").values
local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local picker, checks = {}, 0

local function custom(module, log, initial, position)
  return module.new({
    init = function(self)
      assert(self.index == 1 and self.enabled and not self._reset)
      self.content, self.index = vim.deepcopy(initial), position
    end,
    pre_get = function(self, line, current)
      assert(current == picker)
      log[#log + 1] = { "pre", line, self.index }
      if line == "reload" then self.content, self.index = { "other", "items" }, 3 end
    end,
    append = function(self, line, current, keep)
      assert(current == picker)
      log[#log + 1] = { "append", line, keep, self.index }
      table.insert(self.content, line)
      if not keep then self:reset() end
    end,
    reset = function(self)
      self.index = #self.content + 1
      log[#log + 1] = { "reset", self.index }
    end,
  })
end

local function verify(expected, actual, op, line, keep)
  local want = expected[op](expected, line, picker, keep)
  local got = actual[op](actual, line, picker, keep)
  assert(want == got and expected.index == actual.index and vim.deep_equal(expected.content, actual.content),
    vim.inspect({ op, line, want, got, expected.index, actual.index, expected.content, actual.content }))
  checks = checks + 1
end

for _, wrap in ipairs({ false, true }) do
  config.history = { path = dir .. "/unused", cycle_wrap = wrap, limit = 5 }
  for size = 0, 5 do
    local seed = {}
    for i = 1, size do seed[i] = "item" .. i end
    for position = 1, size + 1 do
      for _, direction in ipairs({ "get_next", "get_prev" }) do
        for _, line in ipairs({ "", "draft", "reload", "☕\t" .. string.char(255) }) do
          local want, got = {}, {}
          local a = custom(reference, want, seed, position)
          local b = custom(history, got, seed, position)
          verify(a, b, direction, line)
          verify(a, b, "get_next", "")
          verify(a, b, "get_prev", "")
          verify(a, b, "append", "new", false)
          verify(a, b, "reset")
          assert(vim.deep_equal(want, got), "custom history callback sequence changed")
        end
      end
    end
  end
end

local function read(path)
  local file = assert(io.open(path, "rb"))
  local text = file:read("*a")
  file:close()
  return text
end

local function simple(module, file, limit)
  config.history = { path = dir .. "/" .. file, limit = limit, cycle_wrap = false }
  vim.fn.writefile({ "first", "second", "third" }, config.history.path)
  return module.get_simple_history()
end

for _, limit in ipairs({ 0, 1, 3, 100, false }) do
  local a, b = simple(reference, "reference", limit), simple(history, "actual", limit)
  assert(a.index == b.index and vim.deep_equal(a.content, b.content))
  for _, item in ipairs({
    { "append", "" }, { "append", "third" }, { "append", "fourth" },
    { "append", "fourth" }, { "append", "fifth", true }, { "reset" },
    { "get_prev", "draft" }, { "get_prev", "" }, { "get_next", "" },
    { "append", "øne" }, { "reset" },
  }) do
    verify(a, b, unpack(item))
    local want = table.concat(a.content, "\n") .. "\n"
    assert(vim.wait(1500, function() return read(a.path) == want and read(b.path) == want end, 2),
      "history file mismatch: " .. vim.inspect({ read(a.path), read(b.path), want }))
  end
end

config.history = { path = dir .. "/nested/history", limit = 3, cycle_wrap = true }
local rapid = history.get_simple_history()
for i = 1, 25 do rapid:append(tostring(i), picker) end
assert(vim.wait(1500, function() return read(rapid.path) == "23\n24\n25\n" end, 2))
assert(vim.deep_equal(history.get_simple_history().content, { "23", "24", "25" }))

config.history = false
local saved_notify, notes = vim.notify, {}
vim.notify = function(message, level) notes[#notes + 1] = { message, level } end
local a, b = reference.get_simple_history(), history.get_simple_history()
assert(not a.enabled and not b.enabled)
assert(a:get_prev("") == false and b:get_prev("") == false)
assert(a:get_next("") == false and b:get_next("") == false)
assert(vim.deep_equal(notes[1], notes[2]) and vim.deep_equal(notes[3], notes[4]))
vim.notify = saved_notify


config.history = { path = dir .. "/nested/other", limit = 3, cycle_wrap = true }
local bad = {}
for i = 1, 1000 do
   local ok, err = pcall(history.new, { init = function() error(bad) end })
   assert(not ok and err == bad)
   local success, got = pcall(history.new, setmetatable({}, { __index = function() error(bad) end }))
   assert(not success and got == bad)
end
local path = config.history.path
local raw = string.rep("X", 65535) .. "\r\n" .. "binary\0"..string.char(255).."\r\nlast"
local f = assert(io.open(path, "wb")); f:write(raw); f:close()
local split = history.get_simple_history()
assert(split.index == 3 and split.content[1] == string.rep("X",65535) and split.content[2] == "binary\0"..string.char(255))
assert(vim.wait(2000, function() return next(history._outbox)==nil end, 2))
vim.fn.delete(dir, "rf")
print(("PASS: native Ship history, %d upstream transitions, persistence, callbacks, binary/CRLF and 2000 protected errors"):format(checks))
