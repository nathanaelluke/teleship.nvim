-- Native libuv-pipe regression against the real event loop, with no plugin
-- source tree or dependency on Plenary in this Neovim process.
vim.opt.rtp:prepend(assert(vim.env.SHIP_FINDER_NATIVE))
local api = require "telescope.async_job"
assert(debug.getinfo(api.spawn).what == "C" and not pcall(require, "plenary.async"))
local function eq(a,b) assert(vim.deep_equal(a,b), vim.inspect({a,b})) end
local function wait(check, reason) assert(vim.wait(4000, check, 1), reason or "pipe timeout") end
local function run(fn)
  local co = coroutine.create(fn)
  local task = {}
  local function next_step(...)
    local ok, callback, nargs = coroutine.resume(co, ...)
    if not ok then task.error = callback; task.done = true; error(callback) end
    if coroutine.status(co) == "dead" then task.done = true; return end
    assert(type(callback) == "function" and nargs == 1, "expected callback leaf")
    callback(next_step)
  end
  next_step()
  return function() assert(not task.error, task.error); return task.done end
end
local function read(pipe, ...)
  local lines = {}
  for value in pipe:iter(...) do lines[#lines+1] = value end
  return lines
end
local cmd, opts = api.convert_opts({ "printf", "hello", "%s" })
eq({cmd,opts}, { "printf", { args = { "hello", "%s" } } })
cmd, opts = api.convert_opts({ command = "printf", args = { "abc" }, env = { X = false, [1] = "ABC=v" } })
table.sort(opts.env)
eq(opts, { args = { "abc" }, env = { "ABC=v", "X=false" } })
local function bad(...) assert(not pcall(api.convert_opts, ...)) end
bad(false); bad({}); bad({ "cat", command = "cat" }); bad({ command = "cat", env = "bad" })
local Null = api.NullPipe()
Null:close(); Null:close(); Null:start(); Null:read_start()
assert(Null:read() == nil)
local Subclass = api.LinesPipe:extend()
function Subclass:new(value)
  Subclass.super.new(self)
  self.value = value
end
local p = Subclass("custom")
assert(p.value == "custom" and p.handle and getmetatable(p) == Subclass)
local j = api.spawn({ "printf", "a\\n\\nb\\r\\nEOF", stdout = p })
local pipes = {}
j:_for_each_pipe(function(pipe,x,y) assert(x == 3 and y == 4); pipes[#pipes+1] = pipe end, 3, 4)
assert(pipes[1] == j.stdin and pipes[2] == p and pipes[3] == j.stderr)
eq(read(p), { "a", "", "b", "EOF" })
wait(function() return j.handle:is_closing() end)
assert(j.code == 0 and j.signal == 0 and p.handle:is_closing())
j:close()
local err = api.ErrorPipe()
local silent = api.spawn({ "true", stderr = err })
err:start()
wait(function() return silent.is_shutdown and err.handle:is_closing() end)
local out, stderr = api.LinesPipe(), api.ChunkPipe()
local pair = api.spawn({
  "sh", "-c", "printf 'AababBababXaba'; printf '\\000\\377x\\r' >&2; exit 23",
  stdout = out, stderr = stderr,
})
local lines, chunks
local lines_done = run(function() lines = read(out, false, { split_char = "abab" }) end)
local chunks_done = run(function() chunks = read(stderr) end)
wait(function() return lines_done() and chunks_done() and pair.is_shutdown end)
eq(lines, { "A", "B", "Xaba" })
eq(table.concat(chunks), "\0\255x\r")
assert(pair.code == 23)
local pending = api.LinesPipe()
local sleeping = api.spawn({ "sleep", "30", stdout = pending })
local ended = run(function() eq(read(pending), {}) end)
assert(not ended(), "blocked read not suspended")
sleeping:close()
sleeping:close()
wait(function() return ended() and sleeping.handle:is_closing() end)
assert(pending.handle:is_closing())
local failed = api.ChunkPipe()
assert(not pcall(api.spawn, { "not-found-ship-3271", stdout = failed, skip_validation = true }))
assert(failed.handle:is_closing())
local writer, reader = api.ChunkPipe(), api.ChunkPipe()
local child = api.spawn({ "cat", stdin = writer, stdout = reader })
local data = ("\255hey\0"):rep(8137)
local returned = {}
local read_done = run(function()
  while true do
    local chunk = reader:read()
    if not chunk then break end
    returned[#returned+1] = chunk
  end
end)
local write_done = run(function()
  for _ = 1, 10 do assert(not writer:write(data)) end
  writer:close()
end)
wait(function() return read_done() and write_done() and child.is_shutdown end)
assert(table.concat(returned) == data:rep(10), "writer backpressure or raw stream corrupted")
assert(child.handle:is_closing())
print("PASS: native uv pipes, subclass methods, synchronous and cooperative streaming, concurrent pipes, backpressure, broken spawn, cancellation and EOF")
