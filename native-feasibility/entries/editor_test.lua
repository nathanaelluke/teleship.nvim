-- Compare the data at the picker boundary, not a copy of source logic. The
-- native process loads only binary runtime modules; test doubles intercept
-- picker construction before a UI opens in either reference process.
local out = assert(vim.env.ENTRY_TEST_OUT)
local native = vim.env.ENTRY_RUNTIME
if native then
  vim.opt.rtp:prepend(native)
else
  vim.opt.rtp:prepend((vim.env.PLENARY_DIR or vim.fn.getcwd() .. '/plenary'))
  vim.opt.rtp:prepend((vim.env.UPSTREAM_DIR or vim.fn.getcwd() .. '/upstream'))
end
local oracle = out .. '/editor.mpack'
local checks, count, identity = {}, 0, 0
if native then
  local file = assert(io.open(oracle,'rb'))
  checks = vim.mpack.decode(file:read('*a'))
  file:close()
end
local function record(value,why)
  count = count + 1
  local text = vim.inspect(value,{newline='',indent=''})
  if native then
    assert(checks[count]==text, ('#%d %s: got %s\nref %s'):format(count,why,text,tostring(checks[count])))
  else checks[count]=text end
end
local api, fn = vim.api, vim.fn
local pickers = native and {} or require 'telescope.pickers'
if native then
  package.loaded['telescope.pickers'] = pickers
  if not pcall(require,'telescope.config') then
    package.loaded['telescope.config'] = { values = {
      grep_previewer=function() return {} end, qflist_previewer=function() return {} end, generic_sorter=function() return {} end,
      prefilter_sorter=function(params) return params end,
    } }
  end
end
local list = require(native and 'telescope.builtin' or 'telescope.builtin.__internal')
local captured,notices
if not native then require('telescope.finders').new_table=function(def) return def end end
pickers.new=function(_,settings)
  captured=settings
  return {find=function(self)return self end}
end
vim.notify=function(msg,level)notices[#notices+1]={msg,level}end
local localbuf=api.nvim_create_buf(true,true)
api.nvim_set_current_buf(localbuf)
api.nvim_buf_set_name(localbuf,out..'/editor sample.lua')
api.nvim_buf_set_lines(localbuf,0,-1,false,{'first','  π padding  ','last wrold misspelled','wrold first wrold'})
api.nvim_buf_set_mark(localbuf,'a',2,2,{})
api.nvim_buf_set_mark(localbuf,'A',3,0,{})
vim.cmd('normal! G')
vim.cmd('normal! gg')
local function compare(name,options)
  local opts=vim.tbl_extend('force',{bufnr=localbuf,previewer=false,disable_devicons=true},options or {})
  local inputs,entries={},{}
  captured,notices=nil,{}
  opts.entry_maker=function(item)
    inputs[#inputs+1]=item
    local entry={value=item,ordinal='custom',display=function()return'custom'end}
    entries[#entries+1]=entry
    return entry
  end
  list[name](opts)
  if not native and captured then inputs=captured.finder.results end
  record({captured and captured.prompt_title,notices,#inputs}, name)
  if not captured then return end
  if name=='marks' then assert(captured.push_cursor_on_edit and captured.push_tagstack_on_edit) end
  for i,item in ipairs(inputs) do
    if native then
      assert(rawequal(captured.entries[i],entries[i]) and rawequal(captured.entries[i].display,entries[i].display))
      identity=identity+1
    end
    if name=='vim_options' then
      assert(item.value==api.nvim_get_option_value(item.name,{}),item.name)
      -- Paths, timestamps and other process-specific values naturally vary.
      record({item.name,item.shortname,item.type,item.scope,item.global_local,type(item.value)},name..' '..i)
    else record(item,name..' '..i) end
  end
end
compare('tagstack')
assert(fn.settagstack(0,{items={{tagname='older',from={localbuf,1,3,0}},{tagname='newer',from={localbuf,2,2,0}}}},'r')==0)
for _,scope in ipairs({'all','local','global','unknown'}) do compare('marks',{mark_type=scope}) end
compare('marks')
compare('jumplist')
compare('tagstack')
compare('registers')
compare('vim_options')
vim.opt.spell=true
api.nvim_win_set_cursor(0,{4,14})
compare('spell_suggest')
if native then
  for _,key in ipairs({'marks','registers','jumplist','tagstack','vim_options','spell_suggest'}) do
    assert(debug.getinfo(list[key]).what=='C')
    local err={}
    local ok,got=pcall(list[key],{bufnr=localbuf,entry_maker=function()error(err)end})
    assert(not ok and rawequal(err,got),key..' callback errors must keep identity: '..vim.inspect(got))
  end
  local function pick(name)
    captured,notices=nil,{}
    list[name]({bufnr=localbuf,disable_devicons=true})
    assert(captured and #captured.entries>0,name)
    return captured
  end
  local marks=pick('marks')
  assert(marks.entries[1].value:sub(1,1)=='a' and marks.entries[2].value:sub(1,1)=='A')
  assert(marks.entries[1].col==3 and marks.entries[1].lnum==2)
  assert(marks.entries[1].value:sub(-14)=='  π padding  ',vim.inspect(marks.entries[1].value))
  local tags=pick('tagstack')
  assert(tags.entries[1].value.tagname=='newer' and tags.entries[2].value.tagname=='older')
  assert(tags.entries[1].value.text=='  π padding  ')
  local options=pick('vim_options')
  local selected,accept,binding,closed
  local actions=require('telescope._entry_actions')
  local previous_actions,previous_state=package.loaded['telescope.actions'],package.loaded['telescope.actions.state']
  package.loaded['telescope.actions.state']={get_selected_entry=function()return selected end}
  package.loaded['telescope.actions']={
    select_default={replace=function(_,f)accept=f end},
    edit_register=actions.edit_register,paste_register=actions.paste_register,close=function(prompt)closed=prompt end,
  }
  assert(options.attach_mappings(1,function()end))
  local feed=api.nvim_feedkeys
  local keys
  api.nvim_feedkeys=function(k)keys=k end
  for _,option in ipairs(options.entries) do
    if option.value.name=='number' or option.value.name=='tabstop' then
      selected=option
      accept()
      assert(keys==(option.value.type=='boolean' and ':set number!' or ':set tabstop='..option.value.value),keys)
    end
  end
  selected={value={name='comments',type='string',value='a b|c\nnext'}}
  accept()
  assert(not keys:find('\n',1,true) and keys:find('\\|',1,true),keys)
  api.nvim_feedkeys=feed
  assert(fn.setreg('a','first\nsecond')==0)
  local registers=pick('registers')
  assert(#registers.entries==46)
  selected=registers.entries[21]
  assert(selected.value=='A' and selected.content=='first\nsecond')
  assert(registers.attach_mappings(399,function(modes,key,f)
    assert(vim.deep_equal(modes,{'i','n'}) and key=='<C-e>')
    binding=f
  end))
  assert(accept==actions.paste_register and binding==actions.edit_register)
  local input=fn.input
  fn.input=function(prompt,old)
    assert(prompt=='Edit [A] ❯ ' and old=='first\nsecond',prompt)
    return 'new value'
  end
  binding(399)
  assert(fn.getreg('a')=='new value' and selected.content=='new value' and selected.ordinal=='A new value')
  local err={}
  fn.input=function()error(err)end
  local ok,got=pcall(binding,399)
  fn.input=input
  assert(not ok and rawequal(got,err))
  local paste=api.nvim_paste
  local result
  api.nvim_paste=function(text,crlf,phase)result={text,crlf,phase}end
  accept(399)
  assert(closed==399 and vim.deep_equal(result,{'new value',true,-1}))
  vim.bo[localbuf].modifiable=false
  result=nil
  accept(399)
  assert(result==nil)
  vim.bo[localbuf].modifiable=true
  api.nvim_paste=paste
  package.loaded['telescope.actions'],package.loaded['telescope.actions.state']=previous_actions,previous_state
  local spell=pick('spell_suggest')
  spell.on_select({'wørld|!'})
  assert(api.nvim_get_current_line()=='wrold first wørld|!',api.nvim_get_current_line())
  assert(vim.deep_equal(api.nvim_win_get_cursor(0),{4,#'wrold first wørld|'}))
  spell.on_select({'should not edit'})
  assert(api.nvim_get_current_line()=='wrold first wørld|!')
  assert(#notices==1 and notices[1][1]:find('source line changed',1,true))
  assert(#checks==count)
  print(('PASS native editor sources: %d comparisons, %d custom-entry identities, register/option/spell actions'):format(count,identity))
else
  local file=assert(io.open(oracle,'wb'))
  file:write(vim.mpack.encode(checks))
  file:close()
end
