-- Integration through a real native Picker, with no oracle on runtimepath.
local api, finders, pickers = vim.api, require("telescope.finders"), require("telescope.pickers")
local config, layout = require("telescope.config"), require("telescope.actions.layout")
local strategies, windows = require("telescope.pickers.layout_strategies"), require("telescope.pickers.window")
local mappings = require("telescope.mappings")
local origin = api.nvim_get_current_win()
local function make(extra)
  return pickers.new(vim.tbl_extend("force",{
    finder=finders.new_table({results={"two","one"}}), initial_mode="normal",
    previewer=false, cache_picker=false, history=false,
  },extra or {}))
end
local function idle()
  assert(api.nvim_get_current_win()==origin and #api.nvim_list_wins()==1,"leaked picker windows")
end
local function throws_same(marker, f,...)
  local ok,why=pcall(f,...)
  assert(not ok and rawequal(why,marker), "lost error identity: "..vim.inspect(why))
end
local mark={}
local function stop() error(mark,0) end
local mapbuf=api.nvim_create_buf(false,true)
throws_same(mark,mappings.apply_keymap,mapbuf,stop,{})
throws_same(mark,mappings.apply_keymap,mapbuf,function(_,map)
  map("n","x",function() end,setmetatable({},{__newindex=stop}))
end,{})
mappings.apply_keymap(mapbuf,function(_,map)
  map("n","x",stop)
  return false
end,{})
local found=false
for _,m in ipairs(api.nvim_buf_get_keymap(mapbuf,"n")) do
  if m.lhs=="x" then throws_same(mark,m.callback);found=true end
end
assert(found)
api.nvim_buf_delete(mapbuf,{force=true})
for _,opts in ipairs({
  {attach_mappings=stop}, {layout_config={width=stop}}, {get_window_options=stop},
  {create_layout=stop}, {create_layout=function() return {mount=stop,unmount=function() error('ignored') end} end},
  {create_layout=function() return setmetatable({},{__index=stop}) end},
}) do
  local bad=make(opts)
  throws_same(mark,bad.find,bad)
  idle()
end
throws_same(mark,make,{winblend=stop})
throws_same(mark,require('telescope.config.resolve').resolve_width({padding=stop}),{},155,46)
local bad=make({layout_config={width=stop}})
throws_same(mark,windows.get_window_options,bad,155,46)
idle()
vim.o.columns=155
vim.o.lines=48
vim.o.winblend=16
assert(type(config.values.winblend)=="function" and config.values.winblend()==16)
local inherited=make()
assert(inherited.window.winblend==16)
vim.o.winblend=7
assert(config.values.winblend()==7 and inherited.window.winblend==16)
local count=0
local custom={window={winblend=function() count=count+1;return 27 end,border=true},
  layout_strategy='horizontal',cycle_layout_list={'vertical','center'},
  layout_config={width=.67,vertical={width=.55},height=.6,preview_cutoff=1}}
local snapshot=vim.deepcopy(config.values.layout_config)
local p=make(custom)
assert(count==1 and p.window.winblend==27 and p.window.border)
assert(p.layout_config.horizontal.width==.67 and p.layout_config.vertical.width==.55)
assert(p.layout_config.horizontal.height==.6 and p.layout_config.vertical.height==.6)
assert(p.__cycle_layout_list==custom.cycle_layout_list)
local win,info,frame=p:_create_window("test",{width=40,minheight=5,border=true,enter=false,line=5,col=3})
assert(win==info.win_id and frame==info.border.win_id and win~=frame)
assert(vim.wo[win].winblend==27 and vim.wo[frame].winblend==27)
info.border:change_title("Copied","SW")
assert(api.nvim_win_get_config(frame).footer[1][1]==" Copied ")
api.nvim_win_close(win,true)
assert(not api.nvim_win_is_valid(frame))
idle()
p:find()
assert(vim.wo[p.prompt_win].winblend==27 and vim.wo[p.results_win].winblend==27)
assert(vim.deep_equal(p:get_window_options(155,46),windows.get_window_options(p,155,46)))
layout.toggle_prompt_position(p.prompt_bufnr)
assert(p.layout_config.horizontal.prompt_position=="top")
assert(api.nvim_win_get_config(p.prompt_win).row<api.nvim_win_get_config(p.results_win).row)
layout.toggle_mirror(p.prompt_bufnr)
assert(p.layout_config.horizontal.mirror==true)
layout.cycle_layout_next(p.prompt_bufnr)
assert(p.layout_strategy=="vertical")
layout.cycle_layout_next(p.prompt_bufnr)
assert(p.layout_strategy=="center")
layout.cycle_layout_prev(p.prompt_bufnr)
assert(p.layout_strategy=="vertical" and count==1)
p:close()
idle()
assert(vim.deep_equal(snapshot,config.values.layout_config))
assert(custom.layout_config.horizontal==nil and custom.layout_config.vertical.height==nil)
local calls=0
local ext
strategies.owned=function(obj,cols,rows)
  calls=calls+1
  assert(rawequal(ext,obj) and cols==155 and rows==46)
  return {prompt={col=2,line=6,width=52,height=1,border=false},
          results={col=2,line=7,width=52,height=9,border=false}}
end
strategies._configurations.owned={mirror={"allow"},prompt_position={"allow"}}
ext=make({layout_strategy='owned'})
ext:find()
assert(api.nvim_win_get_config(ext.results_win).height==9)
local n=calls
layout.toggle_mirror(ext.prompt_bufnr)
layout.toggle_prompt_position(ext.prompt_bufnr)
assert(calls==n+2 and ext.layout_config.owned.mirror and ext.layout_config.owned.prompt_position=="top")
ext:close()
strategies.owned=nil
strategies._configurations.owned=nil
idle()
print("PASS: native Picker.window, action cycles, overridden layout strategy, callback identity and cleanup")
-- The default layout can be built and owned by a plugin before :find().
local owner=make({prompt_title="Source", results_title="Results"})
local panel=owner:create_layout()
assert(panel.picker==owner)
panel:mount()
local r=panel.results
assert(api.nvim_win_is_valid(r.winid) and api.nvim_win_is_valid(r.border.winid))
assert(r.winid~=r.border.winid)
assert(api.nvim_buf_get_lines(r.border.bufnr,0,1,false)[1]:find(" Results ",1,true))
r.border:change_title("Moved","SW")
assert(api.nvim_buf_get_lines(r.border.bufnr,-2,-1,false)[1]:find(" Moved ",1,true))
panel:update()
assert(panel.results==r and api.nvim_win_is_valid(r.border.winid))
panel:unmount()
idle()
local hooked=make()
local base, history=hooked._create_window,{}
function hooked:_create_window(source,options)
  assert(source=="" and options.minheight==options.height)
  history[#history+1]=options.highlight
  if options.highlight=="TelescopeResultsNormal" then
    assert(options.focusable==true)
    assert(options.titlehighlight=="TelescopeResultsTitle")
    options.title="Delegated"
  end
  local win, opts, frame=base(self, source, options)
  assert(api.nvim_win_is_valid(win) and opts.border.win_id==frame)
  return win,opts,frame
end
hooked:find()
assert(vim.deep_equal(history,{"TelescopeResultsNormal","TelescopePromptNormal"}))
local border=hooked.layout.results.border
assert(api.nvim_buf_get_lines(border.bufnr,0,1,false)[1]:find(" Delegated ",1,true))
hooked:full_layout_update()
assert(#history==2 and hooked.layout.results.border==border)
hooked:close()
idle()
local broken=make()
function broken:_create_window(...)
  base(self,...)
  error(mark,0)
end
throws_same(mark,broken.find,broken)
idle()
local alternate=make()
local foreign=api.nvim_create_buf(false,true)
function alternate:_create_window(source,opt)
  if opt.highlight=="TelescopePromptNormal" then return base(self,source,opt) end
  return api.nvim_open_win(foreign,false,{relative="editor",row=2,col=2,width=30,height=10}),{}
end
alternate:find()
assert(alternate.results_bufnr==foreign)
alternate:full_layout_update()
alternate:close()
idle()
assert(api.nvim_buf_is_valid(foreign),"picker deleted an extension-owned buffer")
api.nvim_buf_delete(foreign,{force=true})
print("PASS: direct layout ownership, border titles, delegated and external window hooks, rollback")

-- Retained layouts must not acquire handles from a later :find().
local kept=make()
kept:find()
local prior=kept.layout
kept:close()
kept:find()
local new=kept.layout
local result=new.results.winid
prior:unmount()
assert(new~=prior and api.nvim_win_is_valid(result) and #api.nvim_list_wins()==5)
assert(not pcall(prior.update, prior))
assert(api.nvim_win_is_valid(result) and #api.nvim_list_wins()==5)
kept:close()
idle()
print("PASS: stale default layout cannot update or unmount another mount")
