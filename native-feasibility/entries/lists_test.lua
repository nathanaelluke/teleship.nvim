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
local oracle = out .. '/lists.mpack'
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
  -- Stop at the public factory boundary in this source-only test. lists_ui
  -- exercises the real buffer previewer, lifecycle events and scratch cache.
  local available,previewers=pcall(require,'telescope.previewers')
  if not available then
    previewers={}
    package.loaded['telescope.previewers']=previewers
  end
  previewers.new_buffer_previewer=function(spec) return spec end
  if not pcall(require,'telescope.config') then
    package.loaded['telescope.config'] = { values = {
      qflist_previewer=function() return {} end, generic_sorter=function() return {} end,
      prefilter_sorter=function(params) return params end,
    } }
  end
end
local list = require(native and 'telescope.builtin' or 'telescope.builtin.__internal')
local diagnostics = require 'telescope.builtin.__diagnostics'
if native then
  for _, key in ipairs({'quickfix','loclist','quickfixhistory','diagnostics'}) do
    assert(debug.getinfo(list[key]).what == 'C')
  end
  assert(debug.getinfo(diagnostics.get).what == 'C')
end
local captured, notices
pickers.new = function(opts,settings)
  captured = settings
  return {find=function(self) return self end}
end
vim.notify = function(msg, level) notices[#notices+1]={msg,level} end
local function run(key, options)
  local opts, raw, projected = vim.deepcopy(options or {}), {}, {}
  captured, notices = nil, {}
  local maker = key=='quickfixhistory' and 'make_entry' or 'entry_maker'
  opts[maker] = function(item)
    raw[#raw+1]=item
    if #raw % 4 == 0 then return end
    local entry = { value=item, ordinal=item.text or item.title, display=function() return 'custom' end }
    projected[#projected+1]=entry
    return entry
  end
  local op = key=='diagnostics' and diagnostics.get or list[key]
  op(opts)
  record({captured and captured.prompt_title, notices, #raw},key)
  for i,item in ipairs(raw) do record(item,key..' row '..i) end
  if native and captured then
    assert(#captured.entries==#projected)
    for i,entry in ipairs(projected) do
      assert(rawequal(entry,captured.entries[i]) and rawequal(entry.display,captured.entries[i].display))
      identity = identity+1
    end
  end
  return raw
end
local root = out..'/diagnostic-fixtures'
local function create(path, listed, lines)
  local buf = api.nvim_create_buf(listed,true)
  api.nvim_buf_set_name(buf,root..path)
  api.nvim_buf_set_lines(buf,0,-1,false,fn['repeat']({'  code'},lines or 10))
  return buf
end
local one,two,hidden = create('/project/file a.lua',true),create('/project/β.lua',true),create('/other/abs.x',false)
local bulk=create('/bulk/diag.lua',true,1100)
api.nvim_set_current_buf(two)
fn.setqflist({},'f')
run('quickfix')
run('loclist')
run('quickfixhistory')
local items = {
  {bufnr=one,lnum=2,col=3,text='first',type='W',user_data={origin='primary',numeric=10}},
  {bufnr=two,lnum=3,col=1,text='second',type='E'},
  {bufnr=one,lnum=6,col=7,end_lnum=7,end_col=9,text='π',type='H'},
  {text='invalid list item',valid=0},
  {bufnr=hidden,lnum=1,col=1,text='unlisted',nr=30,type='I'},
}
assert(fn.setqflist({},' ',{title='duplicate',items=items})==0)
local id=fn.getqflist({id=0}).id
assert(fn.setqflist({},' ',{title='empty',items={}})==0)
assert(fn.setqflist({},' ',{title='duplicate',items={items[2]}})==0)
assert(fn.setloclist(0,{},' ',{title='location list',items=items})==0)
run('quickfix')
run('quickfix',{nr=1})
run('quickfix',{nr=2})
run('quickfix',{nr='$'})
run('quickfix',{id=id,nr=3})
run('quickfix',{id=99999})
run('loclist')
run('quickfixhistory')
if native then
  list.quickfixhistory({disable_devicons=true})
  local spec = captured
  assert(#spec.entries==2)
  assert(spec.previewer.title=='Quickfix List Preview')
  assert(spec.previewer:dyn_title({title='named'})=='named')
  assert(spec.previewer:get_buffer_by_name({nr=17})=='quickfixlist_17')
  local entry = spec.entries[1]
  assert(entry.value=='duplicate' and entry.id==id and entry.nr==1 and #entry.items==#items)
  local scratch=api.nvim_create_buf(false,true)
  spec.previewer.state = {bufnr=scratch}
  spec.previewer:define_preview(entry)
  spec.previewer.state.bufname='quickfixlist_1'
  spec.previewer:define_preview({items={}}) -- cached buffer must not be overwritten
  local lines=api.nvim_buf_get_lines(scratch,0,-1,false)
  assert(#lines==#items and lines[1]:find('first',1,true) and lines[2]:find('second',1,true),vim.inspect(lines))
  api.nvim_buf_delete(scratch,{force=true})
  spec.on_select(entry)
  assert(captured.prompt_title=='Quickfix' and #captured.entries==#items)
  local callback,closed
  assert(spec.attach_mappings(991,function(modes,key,fn2)
    assert(vim.deep_equal(modes,{'i','n'}) and key=='<C-q>')
    callback=fn2
  end))
  local loaded=package.loaded
  local prev_actions,prev_state=loaded['telescope.actions'],loaded['telescope.actions.state']
  loaded['telescope.actions']={close=function(prompt) closed=prompt end}
  loaded['telescope.actions.state']={get_selected_entry=function()return entry end}
  callback(991)
  assert(closed==991 and vim.bo.buftype=='quickfix' and fn.getqflist({id=0}).id==id)
  vim.cmd.cclose()
  loaded['telescope.actions'],loaded['telescope.actions.state']=prev_actions,prev_state
  local err={}
  for _,key in ipairs({'quickfix','loclist','quickfixhistory'}) do
    local fail=function() error(err) end
    local ok,got=pcall(list[key],{entry_maker=fail,make_entry=fail})
    assert(not ok and rawequal(got,err),key..' lost error object')
  end
  fn.setqflist({},'f')
  notices={}
  spec.on_select(entry)
  assert(#notices==1 and notices[1][1]:find('no longer available',1,true))
end
local ns=api.nvim_create_namespace('entries.primary')
local alt=api.nvim_create_namespace('entries.secondary')
local function diag(row,kind,code,text)
  return {lnum=row,col=2,severity=kind,code=code,message=text or ('issue '..code),end_lnum=row,end_col=5}
end
local settings={virtual_text=false,signs=false,underline=false}
run('diagnostics')
vim.diagnostic.set(ns,one,{diag(5,1,'P1'),diag(2,4,123),diag(3,3,'I1')},settings)
vim.diagnostic.set(ns,two,{diag(6,2,'W2'),diag(4,2,'PLR0913',' \tπ \nproblem  '),diag(7,1,'E1')},settings)
vim.diagnostic.set(alt,two,{diag(0,3,'I0')},settings)
vim.diagnostic.set(ns,hidden,{diag(1,2,'WH')},settings)
for _,opt in ipairs({
  {},{sort_by='severity'},{namespace=alt},{bufnr=0},{bufnr=one},{bufnr='0'},{namespace={ns,alt}},
  {bufnr=0,sort_by='severity',namespace=ns},
  {severity='e'},{severity='W'},{severity='i'},{severity='n'},{severity='error'},{severity='warn'},{severity_limit='warn'},{severity='unknown'},
  {severity_bound='INFO',severity_limit='HINT'},{severity='warn',severity_limit='INFO'},
  {root_dir=root..'/project/'},{root_dir=true},{no_unlisted=true},{severity={min=2}},
  {bufnr=0,line_width='full'},{line_width='invalid'},{no_unlisted=true,root_dir=root..'/other'},
}) do run('diagnostics',opt) end
local original_clients, original_request=vim.lsp.get_clients,vim.lsp.buf.workspace_diagnostics
local before=#api.nvim_get_autocmds{event='LspRequest'}
local called=0
vim.lsp.get_clients=function(query)
  assert(query.method=='workspace/diagnostic')
  return {[43]={}}
end
vim.lsp.buf.workspace_diagnostics=function()
  called=called+1
  api.nvim_exec_autocmds('LspRequest',{data={request={method='workspace/diagnostic',type='complete'}}})
end
assert(#run('diagnostics',{workspace=true})==8 and called==1)
assert(#api.nvim_get_autocmds{event='LspRequest'}==before)
if native then
  local err={}
  vim.lsp.buf.workspace_diagnostics=function() error(err) end
  local ok,got=pcall(diagnostics.get,{workspace=true})
  assert(not ok and rawequal(got,err))
  assert(#api.nvim_get_autocmds{event='LspRequest'}==before)
  local opts={bufnr=0,disable_devicons=true,show_code=true}
  list.diagnostics(opts)
  assert(captured.prompt_title=='Document Diagnostics' and #captured.entries==4)
  assert(captured.entries[1].type=='ERROR' and captured.entries[1].lnum==8)
  assert(type(captured.entries[1]:display())=='string')
end
vim.lsp.get_clients,vim.lsp.buf.workspace_diagnostics=original_clients,original_request
api.nvim_set_current_buf(bulk)
local rows={}
for i=1099,0,-1 do rows[#rows+1]=diag(i,1+(i%4),i) end
vim.diagnostic.set(ns,bulk,rows,settings)
assert(#run('diagnostics',{bufnr=0})==1100)
local tied={}
for i=1,93 do tied[i]=diag(i%3,1+(i%4),'duplicated-key-'..i) end
vim.diagnostic.set(ns,bulk,tied,settings)
assert(#run('diagnostics',{bufnr=0})==#tied)
run('diagnostics',{sort_by='severity',namespace=ns})
run('diagnostics',{sort_by='buffer',root_dir=root..'/bulk'})
assert(not pcall(diagnostics.get,{sort_by='not_a_valid_comparator'}))
if native then
  assert(not pcall(diagnostics.get,'invalid options'))
  assert(not pcall(list.quickfix,true))
end
if native then
  assert(#checks==count)
  print(('PASS native list sources: %d comparisons, %d custom-entry identities, history actions, preview, workspace cleanup'):format(count,identity))
else
  local file=assert(io.open(oracle,'wb'))
  file:write(vim.mpack.encode(checks))
  file:close()
end
