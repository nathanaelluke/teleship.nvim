-- Real native picker + mappings + selection. Run with the aggregate binary
-- runtime only; no upstream modules, fixture doubles or Lua plugin required.
local api,fn=vim.api,vim.fn
local function active(...)
  assert(select('#',...)==0,'builtin should return zero values')
  return assert(require('telescope.actions.state').get_current_picker(api.nvim_get_current_buf()))
end
local builtin=require 'telescope.builtin'
local actions=require 'telescope.actions'
local state=require 'telescope.actions.state'
local pickers=require 'telescope.pickers'
assert(debug.getinfo(pickers.new).what=='C')
assert(debug.getinfo(builtin.quickfix).what=='C')
vim.o.columns=120
vim.o.lines=40
local original=api.nvim_get_current_buf()
local file=vim.fn.tempname()..'.lua'
local lines={'local foo = 1', 'local bar = 2', 'return foo + bar'}
fn.writefile(lines,file)
vim.cmd.edit(fn.fnameescape(file))
local buf=api.nvim_get_current_buf()
local items={{bufnr=buf,lnum=1,col=7,text='alpha',type='E'},{bufnr=buf,lnum=2,col=7,text='beta',type='W'}}
fn.setqflist({},'f')
assert(fn.setqflist({},' ',{title='first',items=items})==0)
local id=fn.getqflist({id=0}).id
assert(fn.setqflist({},' ',{title='second',items={items[2]}})==0)
assert(fn.setloclist(0,{},' ',{title='locations',items=items})==0)
local function opts(changes)
  return vim.tbl_extend('force',{initial_mode='normal',sorting_strategy='ascending',
    previewer=false,disable_devicons=true},changes or {})
end
local function open(key,changes)
  local p=active(builtin[key](opts(changes)))
  assert(not p.closed and api.nvim_buf_is_valid(p.results_bufnr))
  assert(state.get_current_picker(p.prompt_bufnr)==p)
  assert(p:get_selection() and state.get_selected_entry()==p:get_selection())
  return p
end
local p=open('quickfix',{id=id,nr=2})
assert(p:get_selection().text=='alpha' and #p.entries==2)
assert(api.nvim_buf_get_lines(p.results_bufnr,0,1,false)[1]:find('alpha',1,true))
actions.move_selection_next(p.prompt_bufnr)
assert(p:get_selection().text=='beta')
actions.select_default(p.prompt_bufnr)
assert(p.closed and api.nvim_get_current_buf()==buf)
assert(vim.deep_equal(api.nvim_win_get_cursor(0),{2,7}))
local projected={}
p=open('loclist',{entry_maker=function(row)
  assert(row.filename==file)
  local entry={value=row,ordinal=row.text,display=function()return 'custom-'..row.text end}
  projected[#projected+1]=entry
  return entry
end})
assert(#projected==2 and p:get_selection()==projected[1])
p:set_prompt('beta')
assert(vim.wait(1000,function() return p:get_selection()==projected[2] end))
p:close()
local attached=0
local loaded={}
local event=api.nvim_create_autocmd('User',{pattern='TelescopePreviewerLoaded',callback=function()
  loaded[api.nvim_get_current_buf()]=true
end})
p=open('quickfixhistory',{previewer=true,attach_mappings=function()
  attached=attached+1
  return true
end})
assert(attached==1 and p:get_selection().id==id)
local preview_win=p.preview_win or p.layout.preview.winid
local function preview_buf() return api.nvim_win_get_buf(preview_win) end
assert(vim.wait(1000,function()
  local b=preview_buf()
  local rows=api.nvim_buf_get_lines(b,0,-1,false)
  return loaded[b] and #rows==2 and rows[1]:find('alpha',1,true) and rows[2]:find('beta',1,true)
end),vim.inspect(api.nvim_buf_get_lines(preview_buf(),0,-1,false)))
local first_preview=preview_buf()
assert(vim.bo[first_preview].filetype=='')
actions.move_selection_next(p.prompt_bufnr)
assert(vim.wait(1000,function()
  local b=preview_buf()
  local rows=api.nvim_buf_get_lines(b,0,-1,false)
  return loaded[b] and b~=first_preview and #rows==1 and rows[1]:find('beta',1,true)
end))
actions.move_selection_previous(p.prompt_bufnr)
assert(vim.wait(1000,function() return preview_buf()==first_preview end))
assert(p:get_selection().id==id)
api.nvim_del_autocmd(event)
actions.select_default(p.prompt_bufnr)
assert(p.closed)
local next_picker=state.get_current_picker(api.nvim_get_current_buf())
assert(next_picker and next_picker.prompt_title=='Quickfix' and #next_picker.entries==2)
next_picker:close()
p=open('quickfixhistory')
local mapping
for _,item in ipairs(api.nvim_buf_get_keymap(p.prompt_bufnr,'n')) do
  if item.lhs:lower()=='<c-q>' then mapping=item.callback end
end
assert(mapping,'<C-q> not installed')
mapping()
assert(p.closed and vim.bo.buftype=='quickfix' and fn.getqflist({id=0}).id==id)
vim.cmd.cclose()
local ns=api.nvim_create_namespace('entries-ui')
vim.diagnostic.set(ns,buf,{
  {lnum=0,col=6,severity=1,code='ERR',message='alpha issue'},
  {lnum=1,col=6,severity=2,code=9,message='beta issue'},
},{virtual_text=false,underline=false,signs=false})
p=open('diagnostics',{bufnr=0,namespace=ns})
assert(p:get_selection().type=='ERROR' and p:get_selection().value.code=='ERR')
p:set_prompt(':WARN: ')
assert(vim.wait(1000,function() return p:get_selection() and p:get_selection().type=='WARN' end),
  vim.inspect(api.nvim_buf_get_lines(p.results_bufnr,0,3,false)))
assert(p:get_selection().value.code==9)
actions.close(p.prompt_bufnr)
assert(p.closed and api.nvim_get_current_buf()==buf)
vim.diagnostic.reset(ns,buf)
api.nvim_set_current_buf(original)
api.nvim_buf_delete(buf,{force=true})
fn.delete(file)
print('PASS native list UIs: quickfix jump, loclist callback identity, history preview/select/<C-q>, diagnostics prefilter')
