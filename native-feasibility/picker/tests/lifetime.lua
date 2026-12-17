local function active(...)
  assert(select("#", ...) == 0, "public builtin returned a value")
  return assert(require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf()))
end
-- Re-entrant and interrupted extension operations using isolated editor state.
local a, pickers = vim.api, require "telescope.pickers"
local finders, actions, state = require "telescope.finders", require "telescope.actions", require "telescope.state"
local builtin, ast = require "telescope.builtin", require "telescope.actions.state"
local origin, starting = a.nvim_get_current_win(), vim.o.mousemoveevent
local function expect(ok,what) if not ok then error(what or "assertion failed",2) end end
local function wait(condition, message)
  expect(vim.wait(1800, condition, 1),message)
end
local function idle()
  assert(#state.get_existing_prompt_bufnrs()==0 and #a.nvim_list_wins()==1)
  assert(vim.o.mousemoveevent==starting)
end
local function entry(v) return { display=v, ordinal=v, value=v } end
local function make(opts)
  return pickers.new(vim.tbl_extend("force",{
    finder=finders.new_table{results={"a","b","c"}}, initial_mode="normal", cache_picker=false,
    sorting_strategy="ascending", temp__scrolling_limit=7, history=false
  },opts or {}))
end
local calls, report=0,{}
local p = make{on_close=function(t)
  calls=calls+1
  assert(t.closed and not ast.get_current_picker(t.prompt_bufnr))
end}
assert(select("#", p:find()) == 0, "picker:find returned a value")
assert(vim.o.mousemoveevent)
-- Invalid extension numeric data must not abort the host at the C boundary.
for _,v in ipairs({0/0,math.huge,-math.huge,1e200,-1e200,1e12,-1e12}) do
  for _,method in ipairs({"get_row","get_index","set_selection","can_select_row","move_selection","toggle_selection"}) do
    pcall(p[method],p,v)
  end
end
p:set_selection(0)
local old_prompt=p.prompt_bufnr
local old_marks=a.nvim_get_autocmds{event="VimResized",buffer=old_prompt}
assert(#old_marks>0)
p:set_selection(1)
a.nvim_exec_autocmds("VimResized",{buffer=old_prompt})
assert(p:get_selection().value=="b" and not p.closed)
a.nvim_set_current_win(origin)
wait(function()return p.closed end,"BufLeave did not close live picker")
assert(calls==1)
idle()
assert(select("#", p:find()) == 0, "picker:find returned a value")
assert(p.prompt_bufnr~=old_prompt)
a.nvim_buf_delete(p.prompt_bufnr,{force=true})
wait(function()return p.closed end,"destroyed prompt left picker live")
idle()
-- A queued leave event cannot target another session of the same picker.
assert(select("#", p:find()) == 0, "picker:find returned a value")
a.nvim_set_current_win(origin)
assert(select("#", p:find()) == 0, "picker:find returned a value")
vim.wait(70)
assert(not p.closed and ast.get_current_picker(p.prompt_bufnr)==p)
p:close()
idle()
-- Closing before on_lines is scheduled must not cache rows under the new input.
local iterations=0
local dynamic=finders.new_dynamic{fn=function(q)
  iterations=iterations+1;return {q.."-label"}
end}
local ready=make{finder=dynamic,default_text="original",cache_picker=true}
assert(select("#", ready:find()) == 0, "picker:find returned a value")
assert(ready:get_selection().value=="original-label")
a.nvim_buf_set_lines(ready.prompt_bufnr,0,-1,false,{ready.prompt_prefix.."new"})
ready:close()
local reopened=active(builtin.resume{initial_mode="normal"})
assert(reopened:_get_prompt()=="new" and reopened:get_selection().value=="new-label" and iterations==2)
reopened:close()
state.set_global_key("cached_pickers",{})
idle()
-- Selection callbacks can immediately supersede an in-progress query.
local observed={}
local reentrant=make{finder=dynamic,on_selection_changed=function(t,e)
  observed[#observed+1]=e.value
  if e.value=="-label" then t:set_prompt("inner")end
end}
assert(select("#", reentrant:find()) == 0, "picker:find returned a value")
assert(reentrant:get_selection().value=="inner-label" and #observed==2 and ast.get_selected_entry()==reentrant:get_selection())
reentrant:close()
idle()
-- Every failure must preserve the original error object and release all windows.
for _,key in ipairs({"attach_mappings","on_input_filter_cb","on_selection_changed","get_status_text","display","finder","callback_lookup"}) do
  local marker={key}
  local function fail()error(marker,0)end
  local o={on_close=function() error("cleanup error should not escape",0)end}
  if key=="display" or key=="callback_lookup" then
    local item=entry("bad")
    if key=="display" then item.display=fail
    else item.display=nil;setmetatable(item,{__index=function(_,k)if k=="display" then fail()end end})end
    o.finder=finders.new_table{results={item},entry_maker=function(x)return x end}
  elseif key=="finder" then o.finder=setmetatable({close=fail},{__call=fail})
  else o[key]=fail end
  local picker=make(o)
  local ok,err=pcall(picker.find,picker)
  expect(not ok and err==marker,key.." returned "..vim.inspect(err))
  idle()
end
-- Original references, cancellation and collection under many closure cycles.
local weak=setmetatable({}, {__mode="v"})
for i=1,20 do
  local done, emit
  local source=setmetatable({close=function()end},{__call=function(_,q,e,d)emit=e;done=d end})
  local test=make{finder=source}
  assert(select("#", test:find()) == 0, "picker:find returned a value")
  weak[i]=test
  local old_emit,old_done=emit,done
  test:set_prompt(tostring(i))
  assert(old_emit(entry("stale"))==true)
  old_done()
  local object=entry("active")
  emit(object); done()
  assert(test:get_selection()==object)
  test:close()
  assert(emit(entry("after-close"))==true)
  done()
end
idle()
require("telescope.actions.mt").clear_all()
vim.wait(125)
-- LuaJIT can retain hot-loop locals in trace snapshots independently
-- of the plugin. Drop only this test VM's trace cache before counting.
if jit and jit.flush then jit.flush() end
collectgarbage(); collectgarbage()
local count=0
for k,v in pairs(weak) do count=count+1 end
assert(count==0,"leaked closed picker owners "..count)
local scratch=vim.fn.tempname()
vim.fn.mkdir(scratch,"p")
local function special()
  for i,mode in ipairs({"select_default","select_drop","select_tab_drop","select_horizontal","select_vertical","select_tab"}) do
    local path=scratch.."/"..i.." [T] | # % µ.lua"
    vim.fn.writefile({"target","target text"},path)
    local item=entry(path);item.path=path;item.lnum=2;item.col=3
    local editor=make{finder=finders.new_table{results={item},entry_maker=function(x)return x end}}
    assert(select("#", editor:find()) == 0, "picker:find returned a value")
    actions[mode](editor.prompt_bufnr)
    assert(a.nvim_buf_get_name(0)==path,mode..": "..a.nvim_buf_get_name(0))
    local tabs=(mode=="select_tab" or mode=="select_tab_drop")and 2 or 1
    assert(#a.nvim_list_tabpages()==tabs,mode.." unexpected tabs")
    assert(vim.deep_equal(a.nvim_win_get_cursor(0),{2,3}),mode.." cursor "..vim.inspect(a.nvim_win_get_cursor(0)))
    if tabs==2 then vim.cmd.tabclose() end
    if a.nvim_get_current_win()~=origin then a.nvim_win_close(0,true) end
    idle()
  end
end
local ok,err=xpcall(special,debug.traceback)
vim.fn.delete(scratch,"rf")
assert(ok,err)
print("PASS: prompt teardown, resize, stale-cache guard, reentrant query, callback errors, weak roots, six literal file actions")
