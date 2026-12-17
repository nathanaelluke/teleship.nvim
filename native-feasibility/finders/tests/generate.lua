-- The reference consumes its own finder. The native implementation sees the
-- native finder; manager, sorter and custom picker objects are the same probes.
local base = assert(vim.env.SHIP_FINDER_NATIVE) .. "/lua/telescope/"
local function native(path)
  return assert(package.loadlib(base .. path .. ".so", "luaopen_telescope_" .. path:gsub("/", "_")))()
end
local config = require("telescope.config").values
local state = require("telescope.state")
local actions, which = {}, nil
actions.which_key = function(...) which = {...}; return "ignored" end
package.loaded["telescope.actions"] = actions
local reference = assert(loadfile(assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/actions/generate.lua"))()
package.loaded["telescope.finders"] = native("finders")
local generated = native("actions/generate")
assert(debug.getinfo(generated.refine).what == "C")
for _, impl in ipairs({reference, generated}) do
  local options = {max_height=.25}
  local f = impl.which_key(options)
  collectgarbage("collect")
  assert(select("#",f(22))==0 and which[1]==22 and which[2]==options)
  f = impl.which_key()
  f(34)
  assert(which[1]==34 and which[2]==nil)
end
local values = {"", "act", "red μ", "bin\0"..string.char(255)}
local function trace(impl, line, count, mask, override)
  local log, p, records, options = {}, {}, {}, nil
  local function push(...) log[#log+1] = {...} end
  local function yes(n) return bit.band(mask, n) > 0 end
  local function border(key) return {change_title=function(_,title) push(key,title) end} end
  local function sorter(name)
    return {id=name, _init=function(s) push("init", s.id) end, _destroy=function(s) push("destroy", s.id) end}
  end
  config.generic_sorter = function(opts)
    assert(type(opts)=="table" and next(opts)==nil)
    push("factory")
    return sorter("default")
  end
  config.prompt_prefix = "> "
  p.prompt_prefix = yes(1) and "source > " or "> "
  p.layout = { prompt={border=border("prompt")}, results={border=yes(2) and border("result") or false} }
  p._multi, p.sorter = {}, sorter("old")
  for i=1,count do records[i] = {value=i*3, ordinal=tostring(i), index=30-i, unique={}} end
  p.manager = { iter=function()
    push("iter")
    local i = 0
    return function(token, old)
      assert(token==records and old==records[i])
      i=i+1
      return records[i], "unrelated"
    end, records
  end }
  p.refresh = function(self, finder, opts)
    assert(self == p and (not options or opts==options))
    local seen = {}
    for i,record in ipairs(finder.results) do
      assert(record==records[i] and record.unique==records[i].unique)
      seen[i] = {record.index,record.value}
    end
    assert(#seen==count)
    push("refresh", seen, opts.new_prefix or "-", opts.prompt_to_prefix, opts.prefix_hl_group,
      opts.prompt_prefix, opts.reset_multi_selection, opts.reset_prompt, opts.multi==p._multi, p.sorter.id)
  end
  state.set_status(19,{picker=p})
  state.set_global_key("current_line",line)
  state.set_global_key("history",{append=function(_,s,picker)
    assert(s==line and picker==p)
    push("history",s)
  end})
  if override~="missing" then
    options={prompt_to_prefix=yes(4), prompt_hl_group=yes(8) and "Special" or nil, prompt_title="Prompt",
      results_title="Results", reset_multi_selection=yes(16), reset_prompt=not yes(32), push_history=not yes(64)}
    if override=="false" then options.sorter=false end
    if override=="custom" then options.sorter=sorter("custom") end
  end
  assert(select("#",impl.refine(19,options))==0)
  return log
end
local checks = 0
for mask=0,127 do
  for _,override in ipairs({"missing","default","false","custom"}) do
    local line, count = values[mask%4+1], mask%5
    local expected = trace(reference, line, count, mask, override)
    local actual = trace(generated, line, count, mask, override)
    assert(vim.deep_equal(expected,actual), vim.inspect({mask,override,expected,actual}))
    checks = checks + 1
  end
end
local bad={}
for i=1,1000 do
  local ok, err = pcall(generated.refine, 19, setmetatable({}, {__newindex=function() error(bad) end}))
  assert(not ok and err==bad)
end
print(("PASS: %d native refine traces against upstream, stateful iterators, sorter lifecycle, option identity, which-key and 1000 protected errors"):format(checks))
