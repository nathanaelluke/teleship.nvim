-- Run upstream and the port separately, unloading every Telescope module
-- between runs. The port half has NO upstream runtime path.
local upstream = assert(vim.env.UPSTREAM_DIR)
local root = assert(vim.env.SHIP_FINDER_NATIVE)
local async = require "plenary.async"
local function select_runtime(dir)
  for name in pairs(package.loaded) do
    if name == "telescope" or name:match("^telescope%.") then package.loaded[name] = nil end
  end
  vim.opt.runtimepath:remove(upstream)
  vim.opt.runtimepath:remove(root)
  vim.opt.runtimepath:prepend(dir)
end

local function eq(actual, expected, label)
  if not vim.deep_equal(actual, expected) then
    error(label .. ": got " .. vim.inspect(actual) .. ", expected " .. vim.inspect(expected), 2)
  end
end

local function run_async(fn)
  local ended, problem = false, nil
  async.run(function()
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then problem = err end
  end, function() ended = true end)
  assert(vim.wait(8000, function() return ended end, 1), "finder did not return")
  assert(not problem, problem)
end

local function capture()
  local f = require "telescope.finders"
  local jobs = require "telescope.async_job"
  local records = {}
  local function record(label, finder, prompt, stop)
    local events = {}
    records[label] = events
    finder(prompt, function(entry)
      events[#events + 1] = entry and { entry.index, entry.value } or "rejected"
      return #events == stop
    end, function() events[#events + 1] = "done" end)
    return events
  end
  local function make(value)
    if value ~= "skip" then return { value = value } end
  end
  run_async(function()
    local static = require("telescope.finders.async_static_finder")
    assert(not rawequal(static, f.new_table), "the submodule is not the public wrapper")
    assert(f._async_job == nil and f._async_oneshot == nil)
    assert(not pcall(f.new_table, { missing_results = true }))
    assert(not pcall(static, { "list member", missing_results = true }))
    record("static direct", static({ "raw" }), "")
    record("raw", f.new_table({ "a", "b", "c", "🐈", "\0\255" }), "")
    local t = f.new_table({ results = { "first", "skip", "third", "last" }, entry_maker = make })
    record("static first", t, "", 2)
    record("static replay", t, "anything")
    record("empty", f.new_table({}), "")
    local sparse = { "first", nil, "third", "fourth" }
    record("static sparse", f.new_table({ results = sparse, entry_maker = make }), "")
    record("dynamic sparse", f.new_dynamic({ fn = function() return sparse end, entry_maker = make }), "")
    local d = f.new_dynamic({
      fn = function(p) return { p, "skip", p .. "!" } end, entry_maker = make,
    })
    record("dynamic first", d, "q", 2)
    record("dynamic second", d, "different")
    -- Both of the original callable classes are shared and extensible.
    -- A custom _find may return more than one value or fail in user code.
    for name, ctor in pairs({ dynamic = f.new_dynamic, legacy = f._new }) do
      local x, y = ctor({}), ctor({})
      local c = assert(getmetatable(x))
      local z = c:new({})
      assert(c == getmetatable(y) and c == getmetatable(z) and c == x.__index)
      assert(rawget(x, "_find") == nil and type(x.new) == "function" and type(x.__call) == "function")
      assert(x.close == y.close and x._find == z._find)
      local previous = c._find
      c._find = function(self, ...) return self == x, select("#", ...), nil, "class" end
      local same, count, empty, where = x("hello", nil, true)
      assert(same and count == 3 and empty == nil and where == "class")
      x._find = function() return "override" end
      records["class " .. name] = { x("ignored"), select(4, y("")) }
      c._find = previous
      x._find = function() error("instance error") end
      local ok, err = pcall(x, "ignored")
      assert(not ok and tostring(err):find("instance error", 1, true))
      local prevnew = c.new
      c.new = function(self) assert(self == c); return "custom", 123 end
      local first, second = ctor({})
      c.new = prevnew
      assert(first == "custom" and second == 123)
      z.close()
      z:close()
    end
    local no_opts = f.new_dynamic()
    assert(no_opts and type(no_opts.entry_maker) == "function")
    assert(getmetatable(f.new_async_job({writer = {}})) == getmetatable(f._new({})))
    local wide = {}
    for i = 1, 8235 do wide[i] = i % 11 == 0 and "skip" or i end
    local big = f.new_table({ results = wide, entry_maker = make })
    local n, total, done = 0, 0, 0
    big("", function(entry)
      n, total = n + 1, total + entry.index
      assert(entry.value == entry.index)
    end, function() done = done + 1 end)
    records.wide = { n, total, done }

    local cmd = { "printf", "a\\r\\n\\nskip\\nend\\n" }
    local o = f.new_oneshot_job(cmd, { entry_maker = make })
    record("oneshot first", o, "", 1)
    record("oneshot replay", o, "fresh")
    record("oneshot stop", o, "fresh", 2)
    records.argv = cmd
    local s = require("telescope.finders.async_oneshot_finder")({
      fn_command = function() return { command = "printf", args = { "two\\nthree\\n" } } end,
      results = { { value = "seed", index = 1 } }, entry_maker = make,
    })
    record("seed", s, "")
    record("seed replay", s, "")
    local null = f.new_oneshot_job({ "printf", "one\\ntwo\\000three\\000" }, { split_char = "\0" })
    record("nul", null, "")
    record("no output", f.new_oneshot_job({ "printf", "" }), "")
    local l = f.new_job(function(p)
      if p ~= "" then return { "printf", p .. "\\nskip\\nx\\n" } end
    end, make)
    record("no command", l, "")
    record("live", l, "tomato")
    local another = require("telescope.finders.async_job_finder")({
      command_generator = function() return { "printf", "q\\nr\\ns\\n" } end,
      entry_maker = make,
    })
    record("live early stop", another, "", 1)
  end)
  -- Observe actual first-yield boundaries, not just the final array.
  local seed={}
  for i=1,2001 do seed[i]={index=i,value=tostring(i),ordinal=tostring(i)} end
  local prefetched=require("telescope.finders.async_oneshot_finder")({
    fn_command=function()return {command="printf",args={""}} end,
    results=seed,entry_maker=make,
  })
  run_async(function()prefetched("",function()end,function()end)end)
  for name,source in pairs({cached=prefetched,static=f.new_table({results=seed,entry_maker=function(e)return e end})}) do
    local n,done,finished=0,0,false
    async.run(function()
      source("",function(e)n=n+1;assert(e.index==n and e==seed[n])end,function()done=done+1 end)
    end,function()finished=true end)
    local first=n
    assert(vim.wait(5000,function()return finished end,1),"scheduled finder did not finish")
    records[name.." scheduling"]={first,n,done}
  end
  -- Plenary writers are asynchronous even outside a Plenary coroutine.
  local legacy = f._new({
    fn_command = function(_, prompt)
      return { command = "cat", writer = { command = "printf", args = { prompt .. "\\n\\nskip\\nx\\n" } } }
    end, entry_maker = make,
  })
  local legacy_events = record("writer", legacy, "first", 1)
  assert(vim.wait(4000, function() return legacy_events[#legacy_events] == "done" end, 1), "writer timeout")

  local capped = f._new({
    fn_command = function() return { command = "printf", args = { "1\\n2\\n3\\n4\\n" } } end,
    maximum_results = 4,
  })
  local capped_events = record("maximum", capped, "")
  assert(vim.wait(4000, function() return capped_events[#capped_events] == "done" end, 1), "limit timeout")
  local producer = require("plenary.job"):new({ command = "printf", args = { "from writer\\n" } })
  local connected = f.new_async_job({
    writer = producer, fn_command = function() return { command = "cat", writer = producer } end,
  })
  local connected_events = record("connected writer", connected, "")
  assert(vim.wait(4000, function() return connected_events[#connected_events] == "done" end, 1), "connected timeout")

  for i, opts in ipairs({
    { "echo", "foo", "bar" }, { command = "cat", args = {}, env = { KEY = 8 } },
    { "printf" }, { "abc-no-such", skip_validation = true }, { command = "cat", "cat" },
    { "no-such-executable-x" }, { command = "cat", env = 8 }, {},
  }) do
    local ok, c, spec = pcall(jobs.convert_opts, opts)
    records["cmd " .. i] = ok and { c, spec } or "rejected"
  end
  return records
end

select_runtime(upstream)
local oracle = capture()
select_runtime(root)
assert(debug.getinfo(require("telescope.finders").new_table).what == "C", "expected a native module")
local actual = capture()
for name, expected in pairs(oracle) do eq(actual[name], expected, name) end
eq(vim.tbl_count(actual), vim.tbl_count(oracle), "case count")

local f = require "telescope.finders"
-- Plenary's limit branch delivers one last line before shutdown; the pinned
-- implementation then tries to resume a dead coroutine. Verify the same
-- line count here without reproducing that upstream callback error.
local limited = f._new({
  fn_command = function() return { command = "printf", args = { "1\\n2\\n3\\n" } } end,
  maximum_results = 1,
})
local limited_rows = {}
limited("", function(entry) limited_rows[#limited_rows + 1] = entry.value end,
  function() limited_rows[#limited_rows + 1] = "done" end)
assert(vim.wait(1500, function() return limited_rows[#limited_rows] == "done" end, 1))
eq(limited_rows, { "1", "2", "done" }, "legacy limit")

-- A live prompt supersedes a blocked read. The stale callback must not
-- complete, return a late entry, or keep the read coroutine blocked.
local live = f.new_job(function(p)
  return p == "slow" and { "sleep", "2" } or { "printf", "fresh\\n" }
end)
local stale, ended, fresh = 0, false, {}
local function unwanted() stale = stale + 1 end
async.run(function() live("slow", unwanted, unwanted) end, function() ended = true end)
run_async(function()
  live("fast", function(e) fresh[#fresh + 1] = e.value end,
    function() fresh[#fresh + 1] = "done" end)
end)
assert(vim.wait(500, function() return ended end, 1), "superseded read did not wake")
eq(stale, 0, "superseded callbacks")
eq(fresh, { "fresh", "done" }, "replacement")
ended = false
async.run(function() live("slow", unwanted, unwanted) end, function() ended = true end)
live:close()
live:close()
assert(vim.wait(500, function() return ended end, 1), "cancelled read did not wake")
eq(stale, 0, "cancelled callbacks")

-- A callback that starts a new search and then fails can only cancel its
-- own generation. A failed old invocation must never shut down the new job.
local race, newer = nil, {}
race = f.new_job(function(p)
  if p == "restart" then
    async.run(function()
      race("next", function(e) newer[#newer + 1] = e.value end, function() newer[#newer + 1] = "done" end)
    end)
    error("old generation failed")
  end
  return { "printf", "next\\n" }
end)
run_async(function() assert(not pcall(race, "restart", unwanted, unwanted)) end)
assert(vim.wait(800, function() return newer[#newer] == "done" end, 1), "replacement lost on old error")
eq(newer, { "next", "done" }, "failed old callback")
local cancelled
cancelled = f.new_dynamic({
  fn = function() return { "old" } end,
  entry_maker = function(v) cancelled:close(); return { value = v } end,
})
cancelled("", unwanted, unwanted)
eq(stale, 0, "entry callback cancelled itself")

-- Two consumers during one production pass: only the latest completes,
-- and it sees both the replayed prefix and the remainder from one process.
local launches, second, once = 0, {}, nil
once = require("telescope.finders.async_oneshot_finder")({
  fn_command = function()
    launches = launches + 1
    return { command = "printf", args = { "a\\nb\\nc\\n" } }
  end,
})
run_async(function()
  once("", function()
    once("new", function(entry) second[#second + 1] = entry.value end,
      function() second[#second + 1] = "done" end)
  end, unwanted)
end)
eq(launches, 1, "one-shot launches")
eq(second, { "a", "b", "c", "done" }, "in-progress cache attach")
eq(stale, 0, "old subscriber")

local jobs = require "telescope.async_job"
run_async(function()
  local pipe = jobs.ChunkPipe()
  local job = jobs.spawn({ command = "printf", args = { "a\\rb\\n" }, stdout = pipe })
  local chunks = {}
  for chunk in pipe:iter() do chunks[#chunks + 1] = chunk end
  eq(table.concat(chunks), "a\rb\n", "raw pipe")
  job:close()
  local l = jobs.LinesPipe()
  jobs.spawn({ command = "sh", args = { "-c", 'printf "%s\\n%s" "$VALUE" "$PWD"' },
    stdout = l, env = { VALUE = "env value" }, cwd = root })
  local values = {}
  for line in l:iter(false) do values[#values + 1] = line end
  eq(values, { "env value", root }, "cwd and environment")
end)

-- A direct asynchronous pipe or a one-shot pipe may also receive a plain
-- producer spec. The consumer must see every line and complete only once.
for _, handler in ipairs({
  require("telescope.finders.async_job_finder")({
    command_generator = function() return { "cat" } end,
    writer = { command = "printf", args = { "alpha\\nbeta" } },
  }),
  f.new_oneshot_job({ "cat" }, { writer = { command = "printf", args = { "alpha\\nbeta" } } }),
}) do
  local lines = {}
  run_async(function()
    handler("", function(e) lines[#lines + 1] = e.value end, function() lines[#lines + 1] = "done" end)
  end)
  eq(lines, { "alpha", "beta", "done" }, "asynchronous writer")
end


local failed = jobs.LinesPipe()
assert(not pcall(jobs.spawn, { command = "not-a-real-tool-3475853", stdout = failed }))
assert(failed.handle:is_closing(), "failed spawn leaked pipe")
print(("PASS: %d exact upstream finder traces, replacement, cancellation, in-progress replay and producer pipelines via native callbacks"):format(vim.tbl_count(actual)))
