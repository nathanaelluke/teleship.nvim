local log = require "telescope.log"
assert(debug.getinfo(log.info).what == 'C')
assert(package.loaded['plenary.log'] == nil and package.loaded['plenary.path'] == nil)
local api = vim.api
local root = vim.fn.tempname()
local file = root .. "/nested/logs/telescope.log"
local function read()
  local f = assert(io.open(file, "r"))
  local content = f:read("*a")
  f:close()
  return content
end

assert(log.level == "info" and log.plugin == "telescope")
local modes = { "trace", "debug", "info", "warn", "error", "fatal" }
local function format(console, name, path, line, msg)
  assert(path:match("entries/log_test.lua$") and line > 0, vim.inspect({ path, line, msg }))
  return (console and "console:" or "file:") .. name .. ":" .. msg .. "\n"
end
local logger = log.new({ outfile = file, use_console = false, fmt_msg = format })
local calls = 0
for _, mode in ipairs(modes) do
  for _, prefix in ipairs({ "", "fmt_", "lazy_", "file_" }) do
    assert(type(log[prefix .. mode]) == "function")
  end
  logger["lazy_" .. mode](function() calls = calls + 1; return "test" end)
end
assert(calls == 4)
assert(read() == "file:info:test\nfile:warn:test\nfile:error:test\nfile:fatal:test\n")
logger.level = "debug"
logger.debug("a", 3.14159, -2.777, nil, true, { a = 1 })
logger.fmt_warn("got %s %s", "string", 11)
logger.file_error({ "file", "alone" }, { info_level = 2 })
local fragment = "file:debug:a 3.14 -2.78 nil true " .. vim.inspect({ a = 1 }) ..
  '\nfile:warn:got "string" 11\nfile:error:file alone\n'
assert(read():sub(-#fragment) == fragment, read())
local plain = log.new { use_console = false, use_quickfix = true, outfile = file }
plain.warn("test", 4.125, -4.125)
local qf = vim.fn.getqflist()
assert(#qf == 1 and qf[1].text == "[WARN] test 4.13 -4.13" and qf[1].col == 1, vim.inspect(qf))
assert(api.nvim_buf_get_name(qf[1].bufnr):match("entries/log_test.lua$"))
assert(read():match("%[WARN  .-%] .-entries/log_test.lua:%d+: test 4.13 %-4.13\n$"), read())
local secure = log.new { use_console = "sync", use_file = false, plugin = "foo", highlights = false,
  fmt_msg = function(_, _, _, _, msg) return msg end }
local marker = 'abc" | let g:injected = 1 | "'
secure.info(marker .. "\nnew line")
assert(vim.g.injected == nil)
local function messages() return api.nvim_exec2("messages", { output = true }).output end
assert(messages():find("[foo] " .. marker, 1, true) and messages():find("[foo] new line", 1, true))
secure.use_console = "async"
secure.info("delayed")
assert(vim.wait(2000, function() return messages():find("[foo] delayed", 1, true) ~= nil end))
local custom = log.new { use_console = false, outfile = file, level = "notice",
  modes = { { name = "minor" }, { name = "notice" } }, fmt_msg = format }
custom.minor("excluded")
custom.notice("included")
assert(read():find("file:notice:included", 1, true) and not read():find("excluded", 1, true))
local timer = assert(vim.uv.new_timer())
timer:start(1, 0, function()
  timer:close()
  logger.warn("timer")
end)
assert(vim.wait(2000, function() return read():find("file:warn:timer", 1, true) ~= nil end))
local marker_error = {}
for _, method in ipairs({ "lazy_info", "lazy_warn", "lazy_error" }) do
  local ok,err=pcall(logger[method],function()error(marker_error)end)
  assert(not ok and err==marker_error)
end
local invalid=log.new({ level="missing" })
assert(not pcall(invalid.info,"unknown minimum"))
local throwing=log.new({ use_console=false, use_file=true, outfile=file,
  fmt_msg=function() error(marker_error) end })
local ok,err=pcall(throwing.info,"not emitted")
assert(not ok and err==marker_error)
logger.info("begin"..string.char(0,255).."end")
assert(read():find("begin"..string.char(0,255).."end",1,true))
local prior=log.error
local invalid_message
log.error=function(message)invalid_message=message end
assert(require("telescope.from_entry").path({})==nil)
log.error=prior
assert(invalid_message=="Invalid Entry: '{}'",vim.inspect(invalid_message))
-- Only load the Plenary oracle after all standalone behavior has run.
if vim.env.PLENARY_DIR then
  vim.opt.runtimepath:append(vim.env.PLENARY_DIR)
  local oracle = require "plenary.log"
  for _, precision in ipairs({ 0.01, 0.5, 0.125, 1, 0.000001, false }) do
    local options = {
      use_console = false, level = "trace", use_file = true, float_precision = precision,
      fmt_msg = function(_, name, _, _, msg) return name .. ":" .. msg .. "\n" end,
    }
    local function apply(factory, path)
      local f = factory.new(vim.tbl_extend("force", options, { outfile = path }))
      f.info("test", 0.5, 0.75, -2.5, -1.25, 3.14159, 0, 1, 10000, -12.012)
      f.error({ a = 1, b = "x" }, "\n", "hi", nil, false)
      f.fmt_warn("%s %s %s", 5, "string", { x = { 1, 2 }, y = false })
      f.file_info({ "hello", 1, 2, 3 }, { info_level = 2 })
      f.debug()
      f.trace(nil)
      f.fatal(0/0, math.huge, -math.huge)
      return vim.fn.readfile(path)
    end
    local actual = apply(log, root .. "/new-" .. tostring(precision))
    local expected = apply(oracle, root .. "/ref-" .. tostring(precision))
    assert(vim.deep_equal(actual, expected), vim.inspect({ precision, actual, expected }))
  end
end
vim.fn.delete(root, "rf")
print("PASS: logger routing, precision, levels, all method families, sinks, custom modes and timers")
