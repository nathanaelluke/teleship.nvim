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
local oracle = out .. '/extra.mpack'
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
  if not pcall(require,'telescope.previewers') then
    local function factory() return {} end
    package.loaded['telescope.previewers'] = {
      highlights={new=factory},autocommands={new=factory},
    }
  end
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
local group=api.nvim_create_augroup('EntryExtraFixture',{clear=true})
local invoked=0
local function callback() invoked=invoked+1 end
for _,mode in ipairs({'n','i','c','x'}) do
  vim.keymap.set(mode,'<Plug>Fixture',callback,{desc='EntryExtraFixture global'})
  vim.keymap.set(mode,'<Plug>Fixture',callback,{buffer=0,desc='EntryExtraFixture buffer'})
  vim.keymap.set(mode,' zt',':echo 1<CR>',{desc='EntryExtraFixture space'})
  vim.keymap.set(mode,'ffx',callback,{buffer=0,desc='EntryExtraFixture custom'})
  vim.keymap.set(mode,'qyz',callback,{desc='other'})
end
for _,event in ipairs({'User','BufLeave','CursorMoved','WinEnter','FileType'}) do
  for i=1,12 do
    api.nvim_create_autocmd(event,{group=group,pattern='entries_fixture_'..i,
      callback=callback,desc='test '..event..' '..i})
  end
end
api.nvim_set_hl(0,'EntryExtraFixtureA',{bg='#abcdef'})
api.nvim_set_hl(0,'EntryExtraFixtureB',{link='Normal'})
local function snapshot(name,opts)
  captured,notices=nil,{}
  opts=opts or {}
  opts.previewer=false
  local rows,refs={},{}
  opts.entry_maker=function(item)
    local e={value=item,display='custom',ordinal='custom'}
    rows[#rows+1]=item
    refs[#refs+1]=e
    return e
  end
  list[name](opts)
  assert(captured)
  if not native then rows=captured.finder.results end
  record({captured.prompt_title,notices},name)
  local filtered={}
  for i,item in ipairs(rows) do
    if native then
      assert(rawequal(captured.entries[i],refs[i]))
      identity=identity+1
    end
    if name=='keymaps' then
      if item.desc and item.desc:find('EntryExtraFixture',1,true) then
        filtered[#filtered+1]={item.mode,item.lhs,item.desc,item.buffer,item.noremap,item.callback==callback}
      end
    elseif name=='autocommands' and item.group_name=='EntryExtraFixture' then
      assert(item.callback==callback)
      filtered[#filtered+1]={item.event,item.pattern,item.desc}
    elseif name=='highlights' and item:find('EntryExtraFixture',1,true) then filtered[#filtered+1]=item end
  end
  if name=='keymaps' then
    local widest=0
    for _,item in ipairs(rows) do
      widest=math.max(widest,#require('telescope.utils').display_termcodes(item.lhs))
    end
    if not native then assert(opts.width_lhs==widest+1) end
  end
  if name=='autocommands' then
    -- Upstream may install extra hooks. Compare tied rows against table.sort
    -- over precisely this VM's input, not another process's callback ids.
    local all=api.nvim_get_autocmds({})
    table.sort(all,function(a,b)return a.event<b.event end)
    assert(#all==#rows)
    for i,entry in ipairs(rows) do
      local other=all[i]
      assert(entry.event==other.event and entry.pattern==other.pattern and entry.id==other.id,
             'event tie '..i..': '..vim.inspect({entry,other}))
    end
    table.sort(filtered,function(a,b)return a[3]<b[3]end)
  end
  for i,item in ipairs(filtered) do record(item,name..' row '..i) end
  record(#filtered,name..' count')
end
snapshot('keymaps')
snapshot('keymaps',{modes={'n','n','i','i'}})
snapshot('keymaps',{show_plug=false})
snapshot('keymaps',{only_buf=true})
snapshot('keymaps',{only_buf=true,show_plug=false,modes={'c','x'}})
snapshot('keymaps',{lhs_filter=function(lhs)return lhs:find('ffx',1,true) end})
snapshot('keymaps',{filter=function(map)return map.callback==callback end})
snapshot('keymaps',{lhs_filter=function(lhs)return lhs~='ffx'end,filter=function(map)return map.mode=='n'end})
snapshot('autocommands')
snapshot('highlights')
if native then
  local err={}
  local mutation = {modes={n='n',i='i',x='x'}}
  local seen,changed={},false
  mutation.filter=function(map)
    if not changed then
      changed=true
      local target=mutation.modes
      for key in pairs(target) do target[key]=nil end
      for j=1,100 do target['replacement'..j]='v' end
    end
    if map.lhs=='ffx' then seen[map.mode]=true end
    return false
  end
  list.keymaps(mutation)
  assert(seen.n and seen.i and seen.x and not seen.v)
  for _,filter in ipairs({'lhs_filter','filter','entry_maker'}) do
    local ok,got=pcall(list.keymaps,{[filter]=function()error(err)end})
    assert(not ok and got==err,filter)
  end
  local accept,condition,fallback,selected,closed
  local storage=package.loaded
  storage['telescope.actions.state']={get_selected_entry=function()return selected end}
  storage['telescope.actions']={
    select_default={replace=function(_,f)accept=f end},
    close=function(prompt)closed=prompt end,
  }
  storage['telescope.actions.set']={select={replace_if=function(_,f,g)condition,fallback=f,g end}}
  list.keymaps({modes={'n'},lhs_filter=function(lhs)return lhs=='ffx'end})
  assert(#captured.entries==1)
  selected=captured.entries[1]
  assert(selected.value.callback==callback and selected.desc=='EntryExtraFixture custom')
  assert(captured.attach_mappings(12))
  local feed=api.nvim_feedkeys
  local keys
  api.nvim_feedkeys=function(...)keys={...}end
  accept()
  api.nvim_feedkeys=feed
  assert(closed==12 and vim.deep_equal(keys,{'ffx','t',true}))
  list.highlights({previewer=false})
  for _,entry in ipairs(captured.entries) do
    if entry.value=='EntryExtraFixtureA' then selected=entry; break end
  end
  assert(selected.value=='EntryExtraFixtureA')
  assert(captured.attach_mappings(13))
  local cmd=api.nvim_cmd
  local seen
  api.nvim_cmd=function(info)seen=info end
  accept()
  api.nvim_cmd=cmd
  assert(closed==13 and seen.cmd=='highlight' and seen.args[1]==selected.value and not seen.magic.bar)
  list.autocommands({previewer=false})
  for _,entry in ipairs(captured.entries) do
    if entry.value.group_name=='EntryExtraFixture' then selected=entry; break end
  end
  assert(selected.value.callback==callback and captured.attach_mappings(14))
  assert(condition()==false and selected.filename:match('extra_test.lua$') and selected.col==1)
  assert(selected.lnum==debug.getinfo(callback,'S').linedefined)
  local source=out..'/my fixture.vim'
  fn.writefile({'augroup EntryExtraSource','autocmd User entries_target let g:uncalled_marker = 1','augroup END'},source)
  vim.cmd.source(fn.fnameescape(source))
  selected={value={group_name='EntryExtraSource',event='User',pattern='entries_target'}}
  assert(condition()==false,vim.inspect(selected))
  assert(selected.filename==source and selected.lnum==2 and selected.col==1,vim.inspect(selected))
  assert(vim.g.uncalled_marker==nil)
  selected={value={event='User',pattern='* | let g:uncalled_marker = 1'}}
  assert(condition()==true and vim.g.uncalled_marker==nil)
  local original=print
  local msg
  _G.print=function(text)msg=text end
  fallback()
  _G.print=original
  assert(closed==14 and msg:find('You selected autocmd:',1,true))
  assert(invoked==0)
  assert(#checks==count)
  print(('PASS native keymaps/highlights/autocommands: %d comparisons, %d custom rows, event ties, source navigation'):format(count,identity))
else
  local f=assert(io.open(oracle,'wb'))
  f:write(vim.mpack.encode(checks));f:close()
end
