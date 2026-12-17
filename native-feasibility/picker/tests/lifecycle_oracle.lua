-- Run clean editors separately. Measure callback order at real FileType
-- boundaries, not by simulating an event after the picker already exists.
local api=vim.api
if not arg[1] then
  local script=vim.fn.fnamemodify(debug.getinfo(1,"S").source:sub(2),":p")
  local function observe(side)
    local tmp=vim.fn.tempname()
    local child=vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-n","-l",script,side,tmp},
      {text=true,timeout=15000}):wait()
    assert(child.code==0 and child.signal==0,side..": "..child.stderr..child.stdout)
    local result=vim.json.decode(vim.fn.readfile(tmp)[1])
    vim.fn.delete(tmp)
    return result
  end
  local upstream,native=observe("upstream"),observe("native")
  for key,want in pairs(upstream) do
    assert(vim.deep_equal(want,native[key]),vim.inspect({case=key,upstream=want,native=native[key]}))
  end
  print("PASS: picker constructors, 72 prompt starts, 24 selection boundaries, FileType order, prompt debounce and stale timers")
  return
end
local upstream=arg[1]=="upstream"
if upstream then
  vim.opt.rtp:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(vim.env.UPSTREAM_DIR))
  vim.cmd("runtime plugin/telescope.lua")
else
  vim.opt.rtp:prepend(assert(vim.env.TELESCOPE_NATIVE_RUNTIME))
end
vim.cmd("filetype plugin on")
require("telescope").setup({defaults={cache_picker=false, history=false}})
local pickers,finders,actions,state=require"telescope.pickers",require"telescope.finders",require"telescope.actions",require"telescope.actions.state"
local out={events={},rows={},queries={}}
local function wait(test) assert(vim.wait(2500,test,2)) end
local function list()return finders.new_table{"one","two","three"}end
local class=pickers._Picker
assert(pickers~=class and pickers.new~=class.new and class.__index==class)
assert(pickers.find==nil and pickers.on_close_prompt~=nil and class.on_close_prompt==nil)
local original=class.new
local first,second={},{}
local defaults={finder=list(),prompt_title="fallback",previewer={}}
local opts={prompt_title="override",previewer=false}
class.new=function(self,t)
  assert(self==class and t~=opts and t~=defaults and t.prompt_title=="override")
  assert(t.finder==defaults.finder and t.__hide_previewer==true and t.previewer==defaults.previewer)
  return first,second
end
local x,y=pickers.new(opts,defaults)
assert(x==first and y==second and opts.__hide_previewer==nil and opts.previewer==false)
class.new=original
local direct=class:new({finder=list()})
assert(getmetatable(direct)==class)
local p=pickers.new({limit=3,debounce="80",manager={},_multi={}}, {finder=list()})
assert(getmetatable(p)==class)
assert(p:is_done() and p.manager==false and p.previewer==false and p.default_text==nil and p.all_previewers==nil)
assert(p.track==false and p.push_cursor_on_edit==false and p.push_tagstack_on_edit==false and p.__locations_input==false)
assert(p.__scrolling_limit==250 and p.debounce==80 and select("#", p._on_input_filter_cb("probe"))==0)
assert(type(p._multi.add)=="function" and type(p.get_window_options)=="function")
assert(not pcall(pickers.new,{[false]=true},{finder=list()}))
assert(not pcall(pickers.new,{}, {[4]=true,finder=list()}))
local callback=function()return {prompt="suffix"}end
local child=pickers.new({on_input_filter_cb=callback,__locations_input=true,debounce="bad"},{finder=list()})
assert(child._on_input_filter_cb==callback and child.__locations_input and child.debounce==nil)
local function close(p)
  local win=p.prompt_win
  actions.close(p.prompt_bufnr)
  wait(function()return not api.nvim_win_is_valid(win)end)
end
-- :find() leaves a nil prompt empty until Neovim consumes the startup
-- keys. Explicit "" is different: the prefix is already materialized.
out.initial={}
for _,prefix in ipairs({"","> ","λ ","▶  "}) do
  for _,mode in ipairs({"normal","insert","invalid"}) do
    for _,text in ipairs({false,"","a","ab","λy","λ"}) do
      local notices,saved={},vim.notify
      vim.notify=function(msg,level,options) notices[#notices+1]={msg,level,options and options.title} end
      local t=pickers.new({initial_mode=mode,prompt_prefix=prefix,default_text=text or nil},{finder=list()})
      local function observe()
        return {api.nvim_win_get_cursor(t.prompt_win)[2],api.nvim_buf_get_lines(t.prompt_bufnr,0,1,false)[1]}
      end
      t:find()
      local immediate=observe()
      wait(function() return t:get_selection()~=nil end)
      local settled=observe()
      api.nvim_feedkeys("","x",false)
      out.initial[#out.initial+1]={prefix,mode,text,immediate,settled,observe(),notices}
      close(t)
      vim.notify=saved
    end
  end
end
for _,order in ipairs({"ascending","descending"})do
  for _,scroll in ipairs({"cycle","limit"})do
    for _,start in ipairs({0,1,2,3,4,300})do
      local picker=pickers.new({initial_mode="normal",sorting_strategy=order,scroll_strategy=scroll,
        default_selection_index=start,cache_picker=false},{finder=list()})
      assert(select("#", picker:find()) == 0, "picker:find returned a value")
      wait(function()return picker:get_selection()~=nil end)
      out.rows[#out.rows+1]={order,scroll,start,picker:get_selection().value,picker:get_selection_row()}
      close(picker)
    end
  end
end
local function record(...)out.events[#out.events+1]={...}end
local group=api.nvim_create_augroup("NativeTelescopeActivation",{clear=true})
api.nvim_create_autocmd("User",{group=group,pattern="TelescopeFindPre",callback=function()
  record("before",vim.o.mousemoveevent)
end})
api.nvim_create_autocmd("FileType",{group=group,pattern={"TelescopePrompt","TelescopeResults"},callback=function(event)
  local ok,owner=pcall(state.get_current_picker,event.buf)
  record(event.match,ok and owner~=nil,#vim.fn.win_findbuf(event.buf),vim.bo[event.buf].buftype,
    vim.fn.maparg("<F3>","n")~="")
end})
local times={}
local finder=setmetatable({close=function()end},{__call=function(_,query,add,done)
  out.queries[#out.queries+1]=query
  times[#times+1]=vim.uv.hrtime()
  add({display="file",ordinal="file",value="file"})
  done()
end})
local live=pickers.new({initial_mode="normal",debounce=300,attach_mappings=function(buf,map)
  record("attach",vim.bo[buf].filetype)
  map("n","<F3>",function()end)
  api.nvim_create_autocmd("FileType",{group=group,pattern="TelescopePrompt",callback=function()record("late")end})
  return true
end},{finder=finder})
assert(select("#", live:find()) == 0, "picker:find returned a value")
wait(function()return #out.queries>0 end)
for _,v in ipairs({"a","ab","abc"})do
  api.nvim_buf_set_lines(live.prompt_bufnr,0,1,false,{live.prompt_prefix..v})
  vim.wait(15,function()return false end,2)
end
wait(function()return out.queries[#out.queries]=="abc"end)
assert(#out.queries==2 and times[2]-times[1]>215e6,vim.inspect(out.queries))
close(live)
api.nvim_del_augroup_by_id(group)
if not upstream then
  -- An interrupted timer must not retain the picker or affect its next use.
  local count=0
  local picker=pickers.new({initial_mode="normal",cache_picker=false,debounce=30000},
    {finder=finders.new_dynamic{fn=function(q)count=count+1;return{q.."!"}end}})
  assert(select("#", picker:find()) == 0, "picker:find returned a value")
  picker:set_prompt("new")
  local timer=assert(picker._input_timer)
  assert(count==1 and timer:is_active())
  picker:close()
  assert(timer:is_closing() and not picker._input_timer)
  assert(select("#", picker:find()) == 0, "picker:find returned a value")
  assert(count==2 and picker:get_selection().value=="!")
  picker:close()
  local weak=setmetatable({picker},{__mode="v"})
  picker=nil
  vim.wait(145,function()return false end,5)
  -- Do not count LuaJIT trace snapshots as detached picker owners.
  if jit and jit.flush then jit.flush() end
  collectgarbage();collectgarbage()
  assert(weak[1]==nil,"cancelled input retained a picker")
end
vim.fn.writefile({vim.json.encode(out)},arg[2])
