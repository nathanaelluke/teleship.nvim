-- Exercise actual native source -> finder -> picker -> actions and previewers.
local api,fn=vim.api,vim.fn
local function active(...)
  assert(select('#',...)==0,'builtin should return zero values')
  return assert(require('telescope.actions.state').get_current_picker(api.nvim_get_current_buf()))
end
local builtin=require 'telescope.builtin'
local actions=require 'telescope.actions'
local state=require 'telescope.actions.state'
assert(debug.getinfo(require('telescope.pickers').new).what=='C')
vim.o.columns=124
vim.o.lines=40
local original=api.nvim_get_current_buf()
local function pick(name,settings)
  local opts=vim.tbl_extend('force',{initial_mode='normal',sorting_strategy='ascending',disable_devicons=true},settings or {})
  local p=active(builtin[name](opts))
  assert(not p.closed and state.get_current_picker(p.prompt_bufnr)==p)
  return p
end
local function selected(p,check)
  return vim.wait(2000,function()return p:get_selection() and check(p:get_selection()) end)
end
local function has_preview(p,text)
  local win=p.preview_win or p.layout.preview.winid
  local function contents() return api.nvim_buf_get_lines(api.nvim_win_get_buf(win),0,-1,false) end
  assert(vim.wait(2000,function()
    return table.concat(contents(),'\n'):find(text,1,true)
  end),vim.inspect(vim.list_slice(contents(),1,8)))
end
local called=0
local function fixture()called=called+1 end
vim.keymap.set('n','zXt',fixture,{buffer=0,desc='FixtureKeymap123'})
local p=pick('keymaps',{only_buf=true,modes={'n','n'},lhs_filter=function(lhs)return lhs=='zXt'end})
assert(#p.entries==1 and p:get_selection().value.callback==fixture)
actions.select_default(p.prompt_bufnr)
api.nvim_feedkeys('','x',false)
assert(p.closed and called==1)
api.nvim_set_hl(0,'ShipEntriesSpecialFixture',{bg='#123456',fg='#039987'})
p=pick('highlights',{default_text='ShipEntriesSpecialFixture'})
assert(selected(p,function(e)return e.value=='ShipEntriesSpecialFixture'end))
has_preview(p,'ShipEntriesSpecialFixture')
actions.select_default(p.prompt_bufnr)
assert(p.closed)
local group=api.nvim_create_augroup('ShipEntriesAutoFixture',{clear=true})
api.nvim_create_autocmd('User',{group=group,pattern='SourceFixtureMember',callback=fixture,desc='Never execute this'})
api.nvim_create_autocmd('User',{group=group,pattern='OtherFixtureMember',callback=fixture,desc='Sibling'})
p=pick('autocommands',{default_text='SourceFixtureMember'})
assert(selected(p,function(e)return e.value.pattern=='SourceFixtureMember'end))
has_preview(p,'OtherFixtureMember')
assert(p:get_selection().value.callback==fixture)
actions.select_default(p.prompt_bufnr)
assert(p.closed and called==1)
local info=debug.getinfo(fixture,'S')
assert(fn.fnamemodify(info.source:sub(2),':p')==api.nvim_buf_get_name(0),api.nvim_buf_get_name(0))
assert(api.nvim_win_get_cursor(0)[1]==info.linedefined)
api.nvim_set_current_buf(original)
local file=fn.tempname()..' named source.vim'
fn.writefile({'augroup ShipEntriesLegacyFixture','autocmd User SourceFixtureEx let g:must_not_run = 1','augroup END'},file)
vim.cmd.source(fn.fnameescape(file))
p=pick('autocommands',{default_text='SourceFixtureEx',previewer=false})
assert(selected(p,function(e)return e.value.pattern=='SourceFixtureEx'end))
actions.select_default(p.prompt_bufnr)
assert(p.closed and api.nvim_buf_get_name(0)==file and api.nvim_win_get_cursor(0)[1]==2)
assert(vim.g.must_not_run==nil)
api.nvim_set_current_buf(original)
fn.delete(file)
print('PASS native extra editor UIs: keymap action, highlight and grouped autocommand preview, Lua and Ex callback source')
