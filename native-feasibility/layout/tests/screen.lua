-- Test-only caller of the Ship ABI screen adapter.
local T=require('ship_layouttest')
local api=vim.api
local tested=0
vim.o.scrolloff=7
vim.o.sidescrolloff=11
vim.o.tabstop=5
api.nvim_set_hl(0,'TelescopePromptNormal',{fg=0xfccbac})
local function target()
 local b=api.nvim_create_buf(false,true)
 vim.bo[b].bufhidden='wipe'
 return b
end
local function run(opts,defaults,preview,check)
 local old=api.nvim_get_current_win()
 local bufs={target(),target(),target()}
 local p,r,v=T.test(opts,defaults or {},preview,unpack(bufs))
 assert(p, r)
 assert(api.nvim_get_current_win()==p)
 assert(api.nvim_win_get_buf(p)==bufs[1] and api.nvim_win_get_buf(r)==bufs[2])
 if v>0 then assert(preview and api.nvim_win_get_buf(v)==bufs[3]) end
 local cfgs={}
 for i,w in ipairs({p,r,v}) do
  if w>0 then
    local cfg=api.nvim_win_get_config(w)
    assert(cfg.width>0 and cfg.height>0 and cfg.relative=='editor')
    cfgs[i]=cfg
  end
 end
 assert(vim.wo[p].winhighlight:match('Normal:TelescopePromptNormal'))
 assert(vim.wo[r].winhighlight:match('FloatTitle:TelescopeResultsTitle'))
 assert(vim.wo[p].wrap)
 assert(vim.wo[r].wrap==(opts.wrap_results==true))
 assert(vim.wo[r].winblend==(opts.winblend and 37 or 0))
 assert(vim.wo[r].scrolloff==0 and vim.wo[r].sidescrolloff==0)
 assert(vim.bo[bufs[1]].tabstop==1 and vim.bo[bufs[2]].tabstop==1)
 assert(api.nvim_get_hl(0,{name='TelescopePromptNormal'}).fg==0xfccbac)
 assert(api.nvim_get_hl(0,{name='TelescopeResultsTitle'}).link=='TelescopeTitle')
 if check then check(unpack(cfgs)) end
 for _,w in ipairs({r,v,p}) do if w>0 then api.nvim_win_close(w,true) end end
 for _,buf in ipairs(bufs) do if api.nvim_buf_is_valid(buf) then api.nvim_buf_delete(buf,{force=true}) end end
 assert(api.nvim_get_current_win()==old)
 tested=tested+1
end
for _,size in ipairs({{151,46},{93,34},{43,13},{190,57}}) do
 vim.o.columns=size[1]; vim.o.lines=size[2]
 for _,preview in ipairs({false,true}) do
  for _,strategy in ipairs({'horizontal','vertical','center','cursor','current_buffer','flex','bottom_pane'}) do
   run({layout_strategy=strategy},nil,preview)
   run({layout_strategy=strategy,border=false},nil,preview)
   run({layout_strategy=strategy,border='double',layout_config={prompt_position='top',mirror=true}},nil,preview)
  end
  for _,theme in ipairs({'dropdown','cursor','ivy'}) do run({theme=theme},nil,preview) end
 end
end
local counters={width=0,height=0,preview_width=0}
local o={layout_config={}}
for k in pairs(counters) do
 o.layout_config[k]=function(picker,cols,rows)
  assert(picker==o)
  assert(cols>0 and rows>0)
  counters[k]=counters[k]+1
  return k=='height' and 31 or k=='width' and 111 or 42
 end
end
run(o,{},true,function(p,r,v) assert(v and v.width>0) end)
assert(vim.deep_equal(counters,{width=1,height=1,preview_width=1}),vim.inspect(counters))
run(o,{},false)
assert(counters.preview_width==1)
run({layout_config={width={padding=function()return 5 end},height={0.8,max=32},preview_cutoff=1}},nil,true)
run({layout_config={width=95,prompt_position='top'}},{layout_config={horizontal={width=130,prompt_position='bottom',preview_cutoff=300}}},true,
 function(p,r,v) assert(p.width==93 and p.row<r.row and not v,vim.inspect({p,r,v}))end)
assert(vim.o.scrolloff==7 and vim.o.sidescrolloff==11 and vim.o.tabstop==5)
local counter=0
run({winblend=function()counter=counter+1;return 37 end,wrap_results=true,
  border={true,prompt=false,results={1,0,1,0}},results_title={{pos='NW',text='left'},{pos='SE',text='right'}},
  preview_title=string.rep('α葉',100)},nil,true,function(p,r,v)
  assert(not p.border or p.border=='none',vim.inspect(p))
  assert(r.title[1][1]==' left ' and r.title_pos=='left' and r.footer[1][1]==' right ' and r.footer_pos=='right',vim.inspect(r))
  assert(r.border[4]=='' and r.border[8]=='',vim.inspect(r.border))
  assert(v.title[1][1]:match('… $') and vim.fn.strdisplaywidth(v.title[1][1])<=v.width,vim.inspect(v.title))
end)
assert(counter==1)
local cfg
cfg={get_window_options=function(self,cols,rows)
 assert(self==cfg and cols==190 and rows==55)
 return {prompt={col=4,line=6,width=34,height=1,border=false},results={col=5,line=10,width=45,height=9,border='double',title='Custom'}}
end}
run(cfg,{},true,function(p,r,v)
 assert(p.col==3 and p.row==5 and p.width==34)
 assert(r.col==3 and r.row==8 and r.width==45 and r.height==9 and r.title[1][1]==' Custom ')
 assert(v==nil)
end)
do
 local registry=require'telescope.pickers.layout_strategies'
 local windows=require'telescope.pickers.window'
 local old=registry.horizontal
 local popup={prompt={col=5,line=9,width=32,height=1,border=false},results={col=2,line=10,width=42,height=9,border=false}}
 local calls=0
 local extension={layout_strategy='user_layout'}
 local function supplied(picker,cols,rows)
   assert(rawequal(picker,extension) and cols==190 and rows==55)
   calls=calls+1
   return popup
 end
 local function check(p,r,v)
   assert(not v and p.col==4 and p.row==8 and p.width==32 and r.width==42 and r.height==9,vim.inspect({p,r,v}))
 end
 registry.user_layout=supplied
 assert(rawequal(windows.get_window_options(extension,190,55),popup))
 run(extension,{},false,check)
 extension.layout_strategy='horizontal'
 registry.horizontal=supplied
 assert(rawequal(windows.get_window_options(extension,190,55),popup))
 run(extension,{},false,check)
 registry.horizontal=function() error('layout override failed') end
 extension.get_window_options=supplied
 run(extension,{},false,check)
 extension.get_window_options=nil
 local mounted,err=T.test(extension,{},false,999999,999998,999997)
 assert(not mounted and err:match('layout override failed'),tostring(err))
 registry.horizontal=old
 registry.user_layout=nil
 extension.layout_strategy='fallthrough'
 setmetatable(registry,{__index=function(_,key) if key=='fallthrough' then return supplied end end})
 run(extension,{},false,check)
 setmetatable(registry,nil)
 assert(calls==6,calls)
end
local count=#api.nvim_list_wins()
local p,r=T.test({layout_strategy='bad'},{},true,999899,999898,999897)
assert(not p and r:find('unknown layout strategy'),tostring(r))
local cyc={}; cyc.padding=cyc
p,r=T.test({layout_config={width=cyc}},{},true,999899,999898,999897)
assert(not p and r:find('nesting'),tostring(r))
p,r=T.test({layout_config={width=function() error('bad user width') end}},{},true,999899,999898,999897)
assert(not p and r:find('bad user width'),tostring(r))
p,r=T.test({},{},true,999899,target(),target())
assert(not p and #api.nvim_list_wins()==count,tostring(r))
print('PASS: '..tested..' pure Ship ABI mounts, callback precedence, rollback and stack stability')
local L=require('telescope.pickers.layout')
local events={}
local picker={}
local layout
local function factory(p)
 assert(p==picker)
 layout=L{picker=p,
  mount=function(self)
   events[#events+1]='mount'
   self.w=api.nvim_open_win(target(),false,{relative='editor',col=5,row=3,width=40,height=8,style='minimal'})
  end,
  update=function(self)
   events[#events+1]='update'
   assert(api.nvim_win_is_valid(self.w))
  end,
  unmount=function(self)
   events[#events+1]='unmount'
   api.nvim_win_close(self.w,true)
  end,
 }
 return layout
end
assert(T.custom(picker,{},{})==false)
assert(T.custom(picker,{}, {create_layout=factory})==layout)
assert(vim.deep_equal(events,{'mount','update','unmount'}))
local bad,err=T.custom(picker,{create_layout=function(p)
 local x=factory(p)
 local original=x.mount
 x.mount=function(self)original(self); error('bad external')end
 return x
end},{})
assert(not bad and err:find('bad external'))
assert(events[#events]=='unmount' and #api.nvim_list_wins()==1)
print('PASS: custom layout lifecycle, identity, failed-mount release')

do
 local base={border=true,borderchars={'─','│','─','│','╭','╮','╯','╰'},layout_config={horizontal={width=.8}}}
 local calls=0
 local options={window={border='single',winblend=function()calls=calls+1;return 28 end},layout_config={horizontal={height=.5}}}
 local p={_config_defaults=base,cycle_layout_list={'horizontal','cursor'}}
 assert(T.capture(p,options)==p and calls==1)
 assert(p.window.winblend==28 and p.window.border=='single' and p.window.borderchars==base.borderchars)
 assert(p.__cycle_layout_list==p.cycle_layout_list)
 assert(p.layout_config.horizontal.width==.8 and p.layout_config.horizontal.height==.5)
 p.layout_config.horizontal.width=.4
 assert(not options.layout_config.horizontal.width and base.layout_config.horizontal.width==.8)
 local old=api.nvim_get_current_win()
 local wins=#api.nvim_list_wins()
 local bufs=#api.nvim_list_bufs()
 local opts={width=43,minheight=6,col=12,line=8,enter=false,highlight="TelescopeResultsNormal",border=true,
  title={{text='Shell test',pos='NW'}},borderhighlight='TelescopeResultsBorder',titlehighlight='TelescopeResultsTitle'}
 local win,info,frame=T.window(p,{'line1','line2'},opts)
 assert(win and info.win_id==win and frame>0 and info.border.win_id==frame and frame~=win,vim.inspect({win,info,frame}))
 assert(api.nvim_get_current_win()==old)
 assert(vim.wo[win].winblend==28 and vim.wo[frame].winblend==28 and calls==1)
 assert(api.nvim_win_get_position(win)[1]==7 and api.nvim_win_get_position(win)[2]==11)
 assert(api.nvim_win_get_height(win)==6 and api.nvim_win_get_width(win)==43)
 assert(vim.deep_equal(api.nvim_buf_get_lines(api.nvim_win_get_buf(win),0,-1,false),{'line1','line2'}))
 assert(api.nvim_win_get_config(frame).title[1][1]==' Shell test ')
 info.border:change_title('Moved','SE')
 assert(api.nvim_win_get_config(frame).footer[1][1]==' Moved ')
 api.nvim_win_close(win,true)
 assert(not api.nvim_win_is_valid(frame) and #api.nvim_list_wins()==wins and #api.nvim_list_bufs()==bufs)
 local source=api.nvim_create_buf(false,true)
 local w,opts2,f=T.window(p,source,{width=18,height=1,enter=true,border=false})
 assert(w and opts2.win_id==w and not f and api.nvim_get_current_win()==w)
 assert(api.nvim_win_get_buf(w)==source)
 api.nvim_win_close(w,true)
 assert(api.nvim_buf_is_valid(source))
 api.nvim_buf_delete(source,{force=true})
 for _=1,8 do
  local fail,why=T.window(p,{{}},{width=5})
  assert(not fail and why:match('strings'))
  fail,why=T.window(p,'',{width=5,border=true,borderchars={'XX','│','─','│','╭','╮','╯','╰'}})
  assert(not fail and why~='', 'invalid border was accepted')
  assert(#api.nvim_list_wins()==wins and #api.nvim_list_bufs()==bufs,'failed-window resource leak')
 end
 print('PASS: picker window options, low-level popups, title changes, cleanup')
end
