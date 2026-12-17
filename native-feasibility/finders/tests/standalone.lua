-- No Plenary and no Telescope source tree in this Neovim process.
vim.opt.rtp:prepend(assert(vim.env.SHIP_FINDER_NATIVE))
assert(not pcall(require, "plenary.async"))
local static = require "telescope.finders.async_static_finder"
local f = require "telescope.finders"
local once = require "telescope.finders.async_oneshot_finder"
local job = require "telescope.finders.async_job_finder"
for _, fn in ipairs({ static, once, job, f.new_dynamic, f.new_job, f.new_oneshot_job, f._new }) do
  assert(debug.getinfo(fn).what == "C")
end
local function eq(a, b, label)
  if not vim.deep_equal(a, b) then error((label or "mismatch") .. " " .. vim.inspect(a) .. " != " .. vim.inspect(b), 2) end
end
local function wait(finished, label)
  assert(vim.wait(vim.env.SHIP_GC == "stress" and 60000 or 5000, finished, 1), label or "timeout")
end
local function collect(finder, prompt)
  local rows, done = {}, 0
  finder(prompt or "", function(entry)
    rows[#rows + 1] = entry and entry.value or false
  end, function() done = done + 1 end)
  wait(function() return done > 0 end)
  assert(done == 1)
  return rows
end
local object, user = {}, newproxy(true)
local source = { object, user, "\0\255", function() end, 1 }
local a = static(source)
a("", function(entry)
  assert(rawequal(entry, a.results[entry.index]))
  assert(rawequal(entry.value, source[entry.index]))
end, function() end)
local made = 0
local mapped = static({ results = source, entry_maker = function(v)
  made = made + 1
  if v ~= user then return { value = v } end
end })
assert(made == #source and #mapped.results == 4 and mapped.results[2].index == 3)
local large = {}
for i = 1, 10001 do large[i] = { value = i } end
local fixed = static({ results = large, entry_maker = function(e) return e end })
assert(rawequal(fixed.results[10000], large[10000]))
local n, finished = 0, false
fixed("", function(e) n = n + 1; assert(e.index == n and e.value == n) end, function() finished = true end)
assert(finished and n == #large)
for i = 1, 1200 do
  local err = { id = i }
  local ok, msg = pcall(static, { results = { "x" }, entry_maker = function() error(err) end })
  assert(not ok and rawequal(msg, err), "callback error identity")
  ok, msg = pcall(mapped, "", function() error(err) end, function() end)
  assert(not ok and rawequal(msg, err))
  assert(static({ i }).results[1].value == i)
  if i % 200 == 0 then collectgarbage("collect") end
end
local metabad = {}
for i = 1, 500 do
  local opts = setmetatable({}, { __index = function() error(metabad) end })
  local ok, err = pcall(static, opts)
  assert(not ok and rawequal(err, metabad), "options metamethod error")
  local item = setmetatable({}, { __newindex = function() error(metabad) end })
  ok, err = pcall(static, { results = { "x" }, entry_maker = function() return item end })
  assert(not ok and rawequal(err, metabad), "entry assignment metamethod error")
  assert(static({ "ok" }).results[1].value == "ok")
end
local released = setmetatable({}, { __mode = "v" })
do
  local held = {}
  released[1] = held
  local t = f.new_dynamic({ fn = function() return { held } end })
  assert(rawequal(collect(t)[1], held))
  t.close()
end
collectgarbage("collect")
collectgarbage("collect")
assert(not released[1], "session retained an unused callback")

local bad = f.new_job(function() return { "command-that-doesnt-exist-ship" } end)
assert(not pcall(bad, "", error, error) and not bad._active)
local stale, newer, failed = 0, {}, false
local function unused() stale = stale + 1 end
local live
live = f.new_job(function(prompt)
  if prompt == "old" then
    live("new", function(e) newer[#newer+1] = e.value end, function() newer[#newer+1] = "done" end)
    error("late error")
  end
  return { "printf", prompt .. "\\n" }
end)
assert(not pcall(live, "old", unused, unused))
wait(function() return #newer == 2 end)
eq(newer, { "new", "done" })
local replacement = f.new_job(function(prompt)
  if prompt == "blocked" then return { "sleep", "30" } end
  return { "printf", prompt }
end)
for i = 1, 25 do
  replacement("blocked", unused, unused)
  local pid = replacement.job.pid
  eq(collect(replacement, tostring(i)), { tostring(i) })
  wait(function() return vim.uv.kill(pid, 0) == nil end, "replaced child not reaped")
end
replacement("blocked", unused, unused)
local pid = replacement.job.pid
replacement.close()
replacement:close()
wait(function() return vim.uv.kill(pid, 0) == nil end)
assert(stale == 0)
local seed = { { value = "seed", index = 1 } }
local launches = 0
local reusable = once({
  results = seed, fn_command = function()
    launches = launches + 1
    return { command = "printf", args = { "a\\nskip\\nz\\n" } }
  end,
  entry_maker = function(raw) if raw ~= "skip" then return { value = raw } end end,
})
eq(collect(reusable), { "seed", "a", false, "z" })
eq(collect(reusable, "retry"), { "seed", "a", false, "z" })
assert(launches == 1 and rawequal(seed, reusable.results) and seed[4].index == 4)
local cmd = { "printf", "one\\ntwo\\000three\\000" }
local nul = f.new_oneshot_job(cmd, { split_char = "\0" })
cmd[2] = "mutated"
eq(collect(nul), { "one\ntwo", "three" })
local blob = ("🛠need\0le"):rep(200005)
local wide = f.new_oneshot_job({ "cat" }, { writer = blob .. "\r\nend" })
local large_rows = collect(wide)
assert(#large_rows == 2 and large_rows[1] == blob and large_rows[2] == "end", "large fragment or EOF")
local cross = ("x"):rep(65535) .. "abab" .. ("y"):rep(131071) .. "abab" .. "aba"
local split = f.new_oneshot_job({ "cat" }, { writer = cross, split_char = "abab" })
local fragments = collect(split)
assert(#fragments == 3 and #fragments[1] == 65535 and #fragments[2] == 131071 and fragments[3] == "aba")
local pipe = job({ command_generator = function() return { "cat" } end,
  writer = { command = "printf", args = { "alpha\\n\\nbeta" } } })
eq(collect(pipe), { "alpha", "", "beta" })
local env = f.new_async_job({ cwd = vim.env.SHIP_FINDER_NATIVE, env = { SHIP_TEST = "works" },
  command_generator = function() return { "sh", "-c", 'printf "%s\\n%s" "$SHIP_TEST" "$PWD"' } end })
eq(collect(env), { "works", vim.env.SHIP_FINDER_NATIVE })
local dir = vim.fn.tempname() .. " space # | ü"
assert(vim.fn.mkdir(dir, "p")==1)
vim.env.TELESCOPE_FINDER_TEST_FOLDER = dir
eq(collect(f.new_oneshot_job({ "pwd" }, { cwd = "$TELESCOPE_FINDER_TEST_FOLDER/" })), { dir })
eq(collect(f.new_job(function() return { "pwd" } end, nil, nil, dir)), { dir })
eq(collect(f.new_oneshot_job({ "pwd" }, { cwd = "" })), { vim.uv.cwd() })
vim.env.TELESCOPE_FINDER_TEST_FOLDER = nil
assert(vim.fn.delete(dir, "d")==0)
local held = setmetatable({}, { __mode = "v" })
do
  local subscriber = {}
  held[1] = subscriber
  local done = false
  wide("again", function(e) subscriber[1] = e end, function() done = true end)
  assert(done)
end
collectgarbage("collect")
collectgarbage("collect")
assert(not held[1], "completed listener retained")
print("PASS: standalone native finder identity, 10001 entries, 3400 callback/metatable errors, 25 reaped replacements, binary writers, long lines, cache replay and GC")
