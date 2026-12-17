-- Native editor fixtures with a real picker. No mocked picker or action state.
local api,fn=vim.api,vim.fn
local function active(...)
  assert(select('#',...)==0,'builtin should return zero values')
  return assert(require('telescope.actions.state').get_current_picker(api.nvim_get_current_buf()))
end
local builtin=require 'telescope.builtin'
local actions=require 'telescope.actions'
local state=require 'telescope.actions.state'
assert(debug.getinfo(require('telescope.pickers').new).what=='C')
assert(debug.getinfo(require('telescope._entry_actions').edit_register).what=='C')
vim.o.columns=120
vim.o.lines=40
local initial=api.nvim_get_current_buf()
local file=vim.fn.tempname()..'.lua'
fn.writefile({'first','second line','third','wrold first wrold'},file)
vim.cmd.edit(fn.fnameescape(file))
local buf=api.nvim_get_current_buf()
local function open(key,changes)
  local opts=vim.tbl_extend('force',{initial_mode='normal',previewer=false,
    sorting_strategy='ascending',disable_devicons=true,bufnr=buf},changes or {})
  local p=active(builtin[key](opts))
  assert(not p.closed and state.get_current_picker(p.prompt_bufnr)==p)
  assert(p:get_selection() and state.get_selected_entry()==p:get_selection())
  return p
end
api.nvim_buf_set_mark(buf,'a',2,2,{})
api.nvim_buf_set_mark(buf,'A',3,0,{})
vim.cmd('normal! G')
vim.cmd('normal! gg')
local before=fn.gettagstack().length
local p=open('marks')
assert(p:get_selection().value:sub(1,1)=='a')
actions.select_default(p.prompt_bufnr)
assert(p.closed and api.nvim_get_current_buf()==buf and api.nvim_win_get_cursor(0)[1]==2)
assert(fn.gettagstack().length==before+1)
p=open('jumplist')
assert(type(p:get_selection().value.text)=='string')
p:close()
fn.settagstack(0,{items={{tagname='older',from={buf,1,3,0}},{tagname='newer',from={buf,2,2,0}}}},'r')
p=open('tagstack')
assert(p:get_selection().value.tagname=='newer' and p:get_selection().value.text=='second line')
p:close()
vim.opt.spell=true
api.nvim_win_set_cursor(0,{4,14})
p=open('spell_suggest')
local word=p:get_selection()[1]
assert(type(word)=='string' and word~='wrold')
actions.select_default(p.prompt_bufnr)
assert(p.closed and api.nvim_get_current_line()=='wrold first '..word,api.nvim_get_current_line())
fn.setreg('a','unique-query-123')
p=open('registers')
p:set_prompt('unique-query-123')
assert(vim.wait(1000,function() return p:get_selection() and p:get_selection().value=='A' end))
local selected=p:get_selection()
assert(selected.content=='unique-query-123')
local callback=assert(fn.maparg('<C-e>','n',false,true).callback)
local input=fn.input
fn.input=function(prompt,old)
  assert(prompt=='Edit [A] ❯ ' and old=='unique-query-123')
  return 'changed register'
end
callback()
fn.input=input
assert(fn.getreg('a')=='changed register' and selected.content=='changed register')
actions.select_default(p.prompt_bufnr)
assert(p.closed and api.nvim_get_current_buf()==buf and api.nvim_get_current_line():find('changed register',1,true))
p=open('vim_options')
assert(#p.entries>300)
local selected_option=p:get_selection().value
local feed=api.nvim_feedkeys
local keys
api.nvim_feedkeys=function(k)keys=k end
actions.select_default(p.prompt_bufnr)
api.nvim_feedkeys=feed
assert(keys and keys:find(':set '..selected_option.name,1,true) and not keys:find('\n',1,true),vim.inspect(keys))
p:close()
api.nvim_set_current_buf(initial)
api.nvim_buf_delete(buf,{force=true})
fn.delete(file)
print('PASS native editor UIs: mark navigation/tagstack, jumps, spell replacement, register edit and paste, :set preparation')
