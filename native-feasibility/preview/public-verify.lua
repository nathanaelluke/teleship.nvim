-- External Neovim integration test. Never part of the native runtime.
local p=assert(require('telescope.previewers'))
local api=vim.api
local function eq(a,b)
  assert(vim.deep_equal(a,b),vim.inspect({actual=a,expected=b}))
end
local function wait(f,why) assert(vim.wait(2400,f,5),why or 'timeout') end
local function lines(b) return api.nvim_buf_get_lines(b,0,-1,false) end
assert(require('telescope.previewers.previewer')==p.Previewer)
local bmodule=require('telescope.previewers.buffer_previewer')
local tmodule=require('telescope.previewers.term_previewer')
for _,f in ipairs({p.new,p.new_buffer_previewer,p.new_termopen_previewer,p.Previewer.preview,p.buffer_previewer_maker,bmodule.cat.new,tmodule.cat.new}) do
  assert(debug.getinfo(f,'S').what=='C')
end
-- Buffer constructors are plain tables; terminal constructors have a
-- callable metatable. Public aliases share the exact submodule objects.
assert(p.new_buffer_previewer==bmodule.new_buffer_previewer)
assert(p.new_termopen_previewer==tmodule.new_termopen_previewer)
assert(p.buffer_previewer_maker==bmodule.file_maker)
assert(bmodule.qflist==bmodule.vimgrep and tmodule.qflist~=tmodule.vimgrep)
local bcount,tcount=0,0
for _,mod in ipairs({bmodule,tmodule}) do
  local terminal=mod==tmodule
  for name,factory in pairs(mod)do
    if type(factory)=='table' then
      local key=not terminal and tmodule[name] and 'vim_buffer_'..name or name
      assert(p[key]==factory,key)
      if terminal then
        tcount=tcount+1
        assert(rawget(factory,'__call')==nil and type(getmetatable(factory).__call)=='function')
      else
        bcount=bcount+1
        assert(getmetatable(factory)==nil and type(rawget(factory,'__call'))=='function')
      end
      assert(not pcall(factory.new))
      local ok,msg=pcall(terminal and factory or factory.__call)
      assert(not ok and msg:find('attempt to call a table value',1,true),msg)
      local instance=factory.new({})
      assert(type(instance._setup_func)=='function' and type(instance:_setup_func())=='table')
      assert(type(instance._teardown_func)=='function' and type(instance._scroll_fn)=='function')
      assert((type(instance._send_input)=='function')==terminal)
      assert((type(instance._scroll_horizontal_fn)=='function')~=terminal)
      if name~='display_content' and name~='pickers' then
        eq(instance:_title_fn(),instance:title(nil,false))
      end
      if tmodule[name] then
        eq(instance:_dyn_title_fn({filename='file.lua'}),instance:title({filename='file.lua'},true))
      end
      instance:teardown()
    end
  end
end
eq(bcount,18);eq(tcount,3)
local tools=require('telescope.previewers.utils')
eq(select('#',tools.filetype_detect(nil)),0)
eq(tools.filetype_detect(setmetatable({},{__tostring=function()return 'actual.lua' end})),'lua')
local missing=p.new({})
local messages,notify={},vim.notify
vim.notify=function(message,level,opts)
  assert(level==vim.log.levels.ERROR and opts.title=='telescope.nvim')
  messages[#messages+1]=message
end
missing:send_input('x');missing:scroll_fn(1);missing:scroll_horizontal_fn(-1)
vim.notify=notify
for i,key in ipairs({'send_input','scroll_fn','scroll_horizontal'})do
  eq(messages[i],'[telescope.previewer.'..key..']: not defined for this previewer')
end
local fixture=vim.env.PREVIEW_FIXTURE..'.lua'
local f=assert(io.open(fixture,'wb'))
f:write('local a = 1\nlocal b = 2\nreturn a + b\n')
f:close()
local holder=api.nvim_create_buf(false,true)
local win=api.nvim_open_win(holder,false,{relative='editor',row=0,col=0,width=52,height=10})
local state={layout={preview={winid=win}}}
local function reopen()
  if api.nvim_win_is_valid(win) then api.nvim_win_close(win,true) end
  local ph=api.nvim_create_buf(false,true)
  win=api.nvim_open_win(ph,false,{relative='editor',row=0,col=0,width=52,height=10})
  state.layout.preview.winid=win
end
local function current() return api.nvim_win_get_buf(win) end
local entry={filename=fixture,lnum=3,preview_title='line 3'}
local function generic()
  local calls={}
  local o
  o=p.Previewer:new({
    title='plain',dyn_title=function(self,row) assert(self==o and row==entry);return row.filename end,
    setup=function(self,status) assert(self==o and status==state);calls[#calls+1]='setup';return {foo=3} end,
    preview_fn=function(self,row,status)
      assert(self==o and row==entry and status==state and self.state.foo==3)
      calls[#calls+1]='preview'; return row
    end,
    scroll_fn=function(self,n) assert(self==o);calls[#calls+1]=n end,
    send_input=function(self,text) assert(self==o);calls[#calls+1]=text end,
    scroll_horizontal_fn=function(self,n) assert(self==o);calls[#calls+1]=n end,
    teardown=function(self) assert(self==o);calls[#calls+1]='end' end,
  })
  assert(getmetatable(o)==p.Previewer)
  eq(o:title(entry,false),'plain');eq(o:title(entry,true),fixture)
  eq(o:title(nil,true),'plain')
  assert(o:preview(entry,state)==entry)
  assert(o:preview(entry,state)==entry)
  o:scroll_fn(-3);o:send_input('u');o:scroll_horizontal_fn(2)
  o:teardown()
  eq(calls,{'setup','preview','preview',-3,'u',2,'end'})
  local o2=p.new({dyn_title=function()return 'd' end,preview_fn=function() error('fixture rejection') end})
  eq(o2:title(nil,true),'')
  local ok,why=pcall(o2.preview,o2,entry,state)
  assert(not ok and why:find('fixture rejection'),why)
  for i=1,100 do
    local ok1,e1=pcall(p.new_buffer_previewer,{})
    local ok2,e2=pcall(p.new_termopen_previewer,{})
    assert(not ok1 and e1:find('define_preview') and not ok2 and e2:find('get_command'))
  end
end
generic()
local events={}
api.nvim_create_autocmd('User',{pattern='TelescopePreviewerLoaded',callback=function(ev) events[#events+1]=ev end})
local setup_count,teardown_count=0,0
local custom
custom=p.new_buffer_previewer({
  setup=function(self) assert(self==custom);setup_count=setup_count+1;return {extra=7} end,
  get_buffer_by_name=function(self,row) return row.filename end,
  define_preview=function(self,row,status)
    assert(self==custom and status==state and self.state.extra==7)
    if not self.state.bufname then api.nvim_buf_set_lines(self.state.bufnr,0,-1,false,{row.preview_title}) end
  end,
  teardown=function(self) assert(self==custom);teardown_count=teardown_count+1 end,
})
custom:preview(nil,state)
local empty=current()
assert(setup_count==0)
-- Real preview swaps are quiet. Empty placeholder creation, the User
-- notification, and explicit user navigation need not be quiet.
local previous_ignore=vim.o.eventignore
vim.o.eventignore='CursorHold'
local swaps=0
local observer=api.nvim_create_autocmd({'BufEnter','BufLeave','BufWinEnter','BufWinLeave','BufHidden'},{
  callback=function()swaps=swaps+1 end,
})
local old_swap=api.nvim_win_set_buf
api.nvim_win_set_buf=function()
  assert(vim.o.eventignore=='all')
  error('mock editor refused swap')
end
local ok,why=pcall(custom.preview,custom,entry,state)
api.nvim_win_set_buf=old_swap
assert(not ok and why:find('mock editor refused swap',1,true),why)
eq(vim.o.eventignore,'CursorHold')
custom:preview(entry,state)
local first=current()
eq(lines(first),{'line 3'})
assert(first==custom.state.bufnr and first~=empty)
wait(function()return #events>0 end,'loaded event')
eq(events[1].data,{filetype='lua',bufname=fixture,title='line 3'})
eq(events[1].buf,first)
custom:preview({filename='second',preview_title='second'},state)
local second=current()
assert(second~=first)
custom:preview({filename=fixture,preview_title='ignored'},state)
eq(current(),first);eq(lines(first),{'line 3'})
assert(setup_count==1)
custom:scroll_fn(1);custom:scroll_horizontal_fn(-1)
eq(swaps,0)
eq(vim.o.eventignore,'CursorHold')
api.nvim_del_autocmd(observer)
vim.o.eventignore=previous_ignore
custom:teardown()
assert(api.nvim_win_is_valid(win),"previewer teardown unexpectedly closed the shared float")
assert(teardown_count==1)
for _,b in ipairs({empty,first,second}) do assert(not api.nvim_buf_is_valid(b)) end
assert(not p.vim_buffer_cat.new({preview=false}))
reopen()
local cat=bmodule.cat.new({cwd=vim.fs.dirname(fixture)})
eq(cat:title(entry,false),'File Preview')
eq(cat:title(entry,true),vim.fs.basename(fixture))
cat:preview(entry,state)
wait(function()return #lines(current())==3 end,'cat preview')
eq(lines(current())[2],'local b = 2')
cat:teardown()
reopen()
local grep=p.vim_buffer_vimgrep.new({cwd=vim.fs.dirname(fixture)})
grep:preview(entry,state)
local firstgrep=current()
wait(function()return api.nvim_win_get_cursor(win)[1]==3 end,'grep')
grep:preview({filename=fixture,lnum=1},state)
eq(current(),firstgrep)
eq(api.nvim_win_get_cursor(win)[1],1)
local original=api.nvim_create_buf(false,true)
api.nvim_buf_set_lines(original,0,-1,false,{'not on disk','unsaved data'})
grep:preview({bufnr=original,value='[No Name]',lnum=2},state)
eq(lines(current()),{'not on disk','unsaved data'})
eq(api.nvim_win_get_cursor(win)[1],2)
grep:teardown()
assert(api.nvim_buf_is_valid(original))
reopen()
local maker_count=0
local made=p.vim_buffer_qflist.new({buffer_previewer_maker=function(path,buf,opts)
  assert(path==fixture and opts.winid==win)
  api.nvim_buf_set_lines(buf,0,-1,false,{'one','two','three'})
  opts.callback(buf)
  maker_count=maker_count+1
end})
made:preview(entry,state)
eq(maker_count,1);eq(api.nvim_win_get_cursor(win)[1],3)
made:teardown()
reopen()
local term_count=0
local term=p.new_termopen_previewer({
  get_command=function(row,status)
    assert(row==entry and status==state)
    term_count=term_count+1
    return {'printf','live terminal'}
  end,
})
term:preview(entry,state)
local terminal=current()
wait(function()return lines(terminal)[1]=='live terminal' end,'terminal command')
assert(term.state.termopen_bufnr==terminal and term.state.termopen_id>0 and vim.bo[terminal].buftype=='terminal')
term:preview(entry,state)
assert(current()==terminal and term_count==1)
term:teardown()
assert(not api.nvim_buf_is_valid(terminal))
reopen()
local term_maker=p.qflist.new({maker=function(path,line,start,finish)
  assert(path==fixture and line==3 and start==2 and finish==4)
  return {'printf','custom term range'}
end})
term_maker:preview({filename=fixture,lnum=3,start=2,finish=4},state)
wait(function()return lines(current())[1]=='custom term range' end,'qflist command')
term_maker:teardown()
if api.nvim_win_is_valid(win) then api.nvim_win_close(win,true) end
assert(os.remove(fixture))
print('native previewers: real public class, callbacks, errors, cache, User event, file/grep/live and terminal lifecycle OK')
