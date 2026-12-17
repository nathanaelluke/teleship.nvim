-- Native editor previewers exercised with real buffers and extmarks. Lua
-- objects here are fixtures supplied to the public module, not runtime shims.
local a=vim.api
local P=require('telescope.previewers')
local function eq(a,b)assert(vim.deep_equal(a,b),vim.inspect({got=a,want=b}))end
local function window()
  local b=a.nvim_create_buf(false,true)
  local w=a.nvim_open_win(b,false,{relative='editor',row=1,col=1,width=61,height=9})
  return w,{layout={preview={winid=w,bufnr=b}},picker={finder={results={}}}}
end
local ns=a.nvim_create_namespace('telescope.previewers')
local function lines(buf)return a.nvim_buf_get_lines(buf,0,-1,false)end
local function marks(buf,n)return a.nvim_buf_get_extmarks(buf,n or ns,0,-1,{details=true})end
local function close(p,w)
  local b=p.state and p.state.bufnr
  p:teardown()
  assert(not b or not a.nvim_buf_is_valid(b))
  if a.nvim_win_is_valid(w)then a.nvim_win_close(w,true)end
end
for _,name in ipairs({'pickers','man','autocommands','highlights','display_content'}) do
  assert(debug.getinfo(P[name].new,'S').what=='C')
  assert(type(require('telescope.previewers.buffer_previewer')[name])=='table')
end
local w,status=window()
local auto=P.autocommands.new({})
local function auto_entry(group,event,pattern,command)
  return {value={group_name=group,event=event,pattern=pattern,command=command}}
end
local auto1=auto_entry('MyGroup','BufRead','*.lua','call mycmd()')
local auto2=auto_entry('Another','InsertLeave','*','echo 1')
local auto3=auto_entry('MyGroup','BufWritePost','*.txt','echo 2')
status.picker.finder.results={auto1,auto2,auto3}
auto:preview(auto1,status)
eq(auto:title(),'Autocommands Preview')
local first=auto.state.bufnr
eq(lines(first),{' augroup: MyGroup - [ 2 entries ]',string.rep('─',61),
  '  BufRead       ▏*.lua    call mycmd()','  BufWritePost  ▏*.txt    echo 2'})
eq(vim.bo[first].filetype,'vim')
eq(marks(first)[1][2],2)
auto:preview(auto3,status)
eq(auto.state.bufnr,first)
eq(#marks(first),1)
eq(marks(first)[1][2],3)
eq(a.nvim_win_get_cursor(w)[1],2)
auto:preview(auto2,status)
assert(auto.state.bufnr~=first)
eq(lines(auto.state.bufnr)[1],' augroup: Another - [ 1 entries ]')
auto:preview(auto1,status)
eq(auto.state.bufnr,first)
close(auto,w)
w,status=window()
a.nvim_set_hl(0,'TelescopeFixtureBlue',{fg=0x8877ff,italic=true})
local hl=P.highlights.new({})
eq(hl:title(),'Highlights Preview')
hl:preview({value='TelescopeFixtureBlue'},status)
first=hl.state.bufnr
local row=a.nvim_win_get_cursor(w)[1]
assert(lines(first)[row]:match('^TelescopeFixtureBlue%s+xxx'),lines(first)[row])
local mark=marks(first)[1]
assert(mark,vim.inspect(marks(first)))
eq(mark[2],row-1)
eq(mark[4].end_col,#'TelescopeFixtureBlue')
eq(mark[4].hl_group,'TelescopePreviewMatch')
hl:preview({value='Normal'},status)
eq(first,hl.state.bufnr)
assert(lines(first)[a.nvim_win_get_cursor(w)[1]]:match('^Normal%s'))
eq(#marks(first),1)
close(hl,w)
w,status=window()
local gallery=P.pickers.new({})
local rows={{display='one'},{display='two'}}
local g={value={prompt_bufnr=70,prompt_title='Recent files',default_text='abc',sorting_strategy='ascending',
  manager={num_results=function()return #rows end,get_entry=function(_,i)return rows[i] end},
  _multi={is_selected=function(_,e)return e==rows[1] end}}}
rows[2].display=function(self)
  assert(self==rows[2] and a.nvim_get_current_buf()==gallery.state.bufnr)
  return 'two',{{{0,2},'String'}}
end
eq(gallery:title(nil,true),'')
eq(gallery:title(g,true),'Recent files ─ abc')
eq(gallery:title(g,false),nil)
gallery:preview(g,status)
first=gallery.state.bufnr
eq(lines(first),{'one','two','','','','','','',''})
eq(marks(first,a.nvim_create_namespace('telescope_mulitselection'))[1][2],0)
eq(marks(first,a.nvim_create_namespace('telescope_entry'))[1][2],1)
g.value.prompt_bufnr=71;g.value.sorting_strategy='descending'
gallery:preview(g,status)
eq(lines(gallery.state.bufnr),{'','','','','','','','two','one'})
g.value.prompt_bufnr=70
gallery:preview(g,status)
eq(gallery.state.bufnr,first)
close(gallery,w)
w,status=window()
local display=P.display_content.new({})
local entry={}
entry.preview_command=function(self,buf)
  assert(entry==self and buf==a.nvim_get_current_buf())
  a.nvim_buf_set_lines(buf,0,-1,false,{'sentinel'})
end
display:preview(entry,status)
eq(lines(display.state.bufnr),{'sentinel'})
local ok,err=pcall(display.preview,display,{},status)
assert(not ok and err:find('preview_command'),err)
entry.preview_command=function()error('client display rejected')end
ok,err=pcall(display.preview,display,entry,status)
assert(not ok and err:find('client display rejected'),err)
close(display,w)
-- Exercise MANWIDTH, literal argv and writer pipeline using a local,
-- disposable executable in place of an optional system man installation.
w,status=window()
local parent=vim.fn.tempname()
assert(vim.fn.mkdir(parent,'p')==1)
assert(vim.uv.fs_symlink(assert(vim.fn.exepath('echo')),parent..'/man'))
local old=vim.env.PATH
vim.env.PATH=parent..':'..old
local pager=P.man.new({PAGER={'cat'}})
local oldsystem=vim.system
local seen={}
vim.system=function(args,opts,callback)
  seen[#seen+1]={args,opts.env.MANWIDTH}
  return oldsystem(args,opts,callback)
end
pager:preview({section='3',value='a b;$x'},status)
assert(vim.wait(2000,function()return lines(pager.state.bufnr)[1]=='3 a b;$x' end,5),vim.inspect(seen))
eq(seen,{{{'man','3','a b;$x'},'61'},{{'cat'},'61'}})
pager:preview({section='3',value='a b;$x'},status)
eq(#seen,2)
vim.system=oldsystem
vim.env.PATH=old
assert(vim.fn.delete(parent,'rf')==0)
close(pager,w)
-- Throwing metadata getters cross protected calls, not the Ship root frame.
-- Unlisted scratch buffers are not ours to destroy. Ditto the currently
-- parked buffer of a second previewer sharing the same window.
w,status=window()
local external=a.nvim_win_get_buf(w)
a.nvim_buf_set_lines(external,0,-1,false,{'unsaved scratch'})
local pa,pb=P.autocommands.new({}),P.autocommands.new({})
status.picker.finder.results={auto1,auto2,auto3}
pa:preview(auto1,status)
local ba=pa.state.bufnr
pb:preview(auto2,status)
local bb=pb.state.bufnr
pb:teardown()
assert(not a.nvim_buf_is_valid(bb) and a.nvim_buf_is_valid(ba))
pa:preview(auto1,status)
eq(pa.state.bufnr,ba)
close(pa,w)
assert(a.nvim_buf_is_valid(external))
eq(lines(external),{'unsaved scratch'})
a.nvim_buf_delete(external,{force=true})
local badmeta={__index=function(_,key)error('bad field: '..key)end}
local badopts=setmetatable({},badmeta)
for _=1,256 do
  local ok,msg=pcall(P.highlights.new,badopts)
  assert(not ok and msg:find('bad field: preview',1,true),msg)
end
w,status=window()
local safe=P.vim_buffer_cat.new({})
for _=1,256 do
  local ok,msg=pcall(safe.preview,safe,setmetatable({},badmeta),status)
  assert(not ok and msg:find('bad field: path',1,true),msg)
end
collectgarbage('collect')
close(safe,w)
print('native editor previewers: autocommand groups, highlight spans, gallery marks, display callback and man pipeline OK')
