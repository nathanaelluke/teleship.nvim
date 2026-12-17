-- All repository mutations are exclusively in a new, isolated disposable repo.
local api=vim.api
local rawmodule=vim.env.GIT_MODULE
local native=require(rawmodule or 'telescope.builtin')
local parent=vim.fn.tempname()
local root=parent..'/repository with spaces'
local sub=root..'/sub'
assert(vim.fn.mkdir(sub,'p')==1)
local function git(...)
  local cmd={'git','-C',root,'-c','user.name=Fixture Person','-c','user.email=fixture@example.invalid','-c','core.hooksPath=/dev/null'}
  vim.list_extend(cmd,{...})
  local r=vim.system(cmd,{clear_env=true,env={PATH=vim.env.PATH,HOME=parent,GIT_CONFIG_GLOBAL='/dev/null',GIT_CONFIG_NOSYSTEM='1'}}):wait()
  assert(r.code==0,r.stderr)
  return vim.trim(r.stdout)
end
local function eq(a,b)assert(vim.deep_equal(a,b),vim.inspect({got=a,want=b}))end
local function write(path,text) local f=assert(io.open(path,'wb'));assert(f:write(text));assert(f:close())end
git('init','-b','main')
eq(git('rev-parse','--show-toplevel'),root)
local file=sub..'/alpha name.lua'
write(file,'local a = 1\nreturn a\n')
write(root..'/first.txt','first\n')
write(root..'/-special\npath','path\n')
git('add','--','.')
git('commit','-m','initial')
local initial=git('rev-parse','--short','HEAD')
git('branch','feat/topic')
git('update-ref','refs/remotes/origin/demo','HEAD')
write(file,'local a = 2\nreturn a\n')
git('add','--','.')
git('commit','-m','change first line')
local second=git('rev-parse','--short','HEAD')
-- Pin Git and editor contexts for installed Git actions as well as direct fixture commands.
for k in pairs(vim.fn.environ()) do if k:match('^GIT_') then vim.env[k]=nil end end
vim.env.HOME=parent
vim.env.GIT_CONFIG_GLOBAL='/dev/null'
vim.env.GIT_CONFIG_NOSYSTEM='1'
vim.env.GIT_AUTHOR_NAME='Fixture'
vim.env.GIT_AUTHOR_EMAIL='fixture@example.invalid'
vim.env.GIT_COMMITTER_NAME='Fixture'
vim.env.GIT_COMMITTER_EMAIL='fixture@example.invalid'
git('config','core.hooksPath','/dev/null')
vim.o.columns=180
vim.o.lines=44
vim.o.hidden=true
local original_dir=vim.uv.cwd()
vim.cmd.cd(vim.fn.fnameescape(root))
vim.cmd.edit(vim.fn.fnameescape(file))
vim.bo.filetype='lua'
local origin=api.nvim_get_current_win()
local orgbuf=api.nvim_get_current_buf()
local state=require('telescope.actions.state')
local actions=require('telescope.actions')
-- Public builtins return zero values, even on an empty result set. The
-- isolated raw-source harness bypasses that public wrapper for inspection.
local function active(...)
  if rawmodule then return ... end
  eq(select('#',...),0)
  return state.get_current_picker(api.nvim_get_current_buf())
end
local messages={}
vim.notify=function(m,l,o) messages[#messages+1]={m,l,o and o.title} end
local function wait(fn,msg)
  assert(vim.wait(2200,fn,5),msg or vim.inspect(messages))
end
local function open(kind,opts)
  assert(api.nvim_get_current_win()==origin)
  local o=vim.tbl_extend('force',{cwd=sub,initial_mode='normal',sorting_strategy='ascending'},opts or {})
  local p,err=active(native['git_'..kind](o))
  assert(p,err)
  local prompt=api.nvim_get_current_buf()
  assert(state.get_current_picker(prompt)==p)
  wait(function()return p:get_selection()~=nil end)
  assert(p.cwd==root,p.cwd)
  assert(not p.closed)
  assert(not o._git_root)
  return p,prompt
end
local function press(prompt,key)
  local found={}
  for _,m in ipairs(api.nvim_buf_get_keymap(prompt,'n')) do
    table.insert(found,m.lhs)
    if m.lhs:lower()==key:lower() then return m.callback() end
  end
  error('no key '..key..' found: '..vim.inspect(found))
end
local function verify_preview(p,needle)
  local function read()
    if not (p.previewer and p.previewer.state and p.previewer.state.bufnr) then return '' end
    local buf=p.previewer.state.bufnr
    if not api.nvim_buf_is_valid(buf) then return '' end
    return table.concat(api.nvim_buf_get_lines(buf,0,-1,false),'\n')
  end
  assert(vim.wait(2200,function()return read():find(needle,1,true) end,5),needle..' / '..read()..' / '..vim.inspect(messages))
end
local function close(p)
  if not p.closed then p:close() end
  wait(function()return api.nvim_get_current_win()==origin and #api.nvim_list_wins()==1 end)
end
local approvals,choice={},2
vim.fn.confirm=function(msg,opts,default)
  eq(default,2);eq(opts,'&Run\n&Cancel');table.insert(approvals,msg)
  return choice
end
local function select(p,value)
  for i=1,p.manager:num_results() do
    if p.manager:get_entry(i).value==value then p:set_selection(i-1);eq(p:get_selection().value,value);return end
  end
  error('missing row '..value)
end
local p,prompt=open('files')
eq(p.prompt_title,'Git Files')
eq(p.manager:num_results(),3)
select(p,'sub/alpha name.lua')
verify_preview(p,'local a = 2')
close(p)
-- A visual range takes precedence over operator mode, and reverse selections
-- are normalized to valid, increasing Git line numbers.
local system, ranges=vim.system,{}
vim.system=function(argv,...)
  for i,arg in ipairs(argv) do
    if arg=='-L' then ranges[#ranges+1]=argv[i+1] end
  end
  return system(argv,...)
end
api.nvim_win_set_cursor(0,{2,0})
api.nvim_feedkeys('Vk','nx',false)
assert(vim.fn.mode()=='V')
local vp=assert(active(native.git_bcommits_range({cwd=sub,current_file=file,operator=true,initial_mode='normal'})))
wait(function()return vp.manager and vp.manager:num_results()==2 end)
eq(ranges[1],'1,2:sub/alpha name.lua')
close(vp)
api.nvim_feedkeys('\27','nx',false)
api.nvim_win_set_cursor(0,{1,0})
active(native.git_bcommits_range({cwd=sub,current_file=file,operator=true,initial_mode='normal'}))
api.nvim_feedkeys('j','nx',false)
wait(function()return api.nvim_get_current_win()~=origin end)
local op=assert(state.get_current_picker(api.nvim_get_current_buf()))
wait(function()return op.manager and op.manager:num_results()==2 end)
eq(ranges[2],'1,2:sub/alpha name.lua')
close(op)
vim.system=system
-- Closing a partially emitted job must stop future writes to that picker.
local onstdout,onexit,killed
vim.system=function(argv,opts,callback)
  if argv[1]=='native-stream-fixture' then
    onstdout,onexit=opts.stdout,callback
    return {kill=function(_,signal)killed=signal end}
  end
  return system(argv,opts,callback)
end
local part=assert(active(native.git_files({cwd=sub,git_command={'native-stream-fixture'},initial_mode='normal'})))
wait(function()return onstdout~=nil end)
onstdout(nil,'sub/alpha name.lua\n')
wait(function()return part:get_selection()~=nil end)
eq(part:get_selection().value,'sub/alpha name.lua')
close(part)
assert(killed)
onstdout(nil,'stale.txt\n')
onexit({code=0,signal=0})
vim.system=system
vim.wait(20,function()return false end,2)
eq(api.nvim_get_current_win(),origin)
assert(part.closed)
-- A porcelain -z rename spans two records, possibly two read events. The
-- first half must never be a selectable path and the second is not a row.
local status_stdout,status_done
vim.system=function(argv,opts,callback)
  if argv[1]=='status-stream-fixture' then
    status_stdout,status_done=opts.stdout,callback
    return {kill=function()end}
  end
  return system(argv,opts,callback)
end
local stream=assert(active(native.git_status({cwd=sub,git_command={'status-stream-fixture','-z'},initial_mode='normal',sorting_strategy='ascending',previewer=false})))
wait(function()return status_stdout~=nil end)
status_stdout(nil,'R  new\nname\0')
vim.wait(25,function()return false end)
assert(not stream:get_selection())
status_stdout(nil,'old\nname\0?? next X\0')
status_done({code=0,signal=0})
vim.system=system
wait(function()return stream.manager and stream.manager:num_results()==2 end)
select(stream,'new\nname')
eq(stream:get_selection().previous,'old\nname')
eq(stream:get_selection().path,root..'/new\nname')
select(stream,'next X')
eq(stream:get_selection().status,'??')
close(stream)
-- Also verify one genuine rename with no regular rows in the repository.
git('mv','--','first.txt','new first.txt')
local renamed=open('status')
eq(renamed.manager:num_results(),1)
eq(renamed:get_selection().value,'new first.txt')
eq(renamed:get_selection().previous,'first.txt')
-- The pinned preview limits diff HEAD to the new path. Git displays it as an addition.
verify_preview(renamed,'+first')
close(renamed)
git('mv','--','new first.txt','first.txt')
eq(git('status','--porcelain=v1'),'')
p,prompt=open('commits')
eq(#p.all_previewers,4)
eq(p:get_selection().value,second)
verify_preview(p,'+local a = 2')
select(p,initial)
verify_preview(p,'+local a = 1')
p:cycle_previewers(1)
verify_preview(p,'+local a = 2')
p:cycle_previewers(1)
p:cycle_previewers(1)
verify_preview(p,'initial')
press(prompt,'<C-r>h')
eq(#approvals,1);eq(git('rev-parse','--short','HEAD'),second)
assert(not p.closed)
close(p)
p,prompt=open('bcommits_range',{from=1,to=1})
eq(p.manager:num_results(),2)
eq(p:get_selection().current_file,file)
select(p,initial)
press(prompt,'<CR>')
eq(#approvals,2)
assert(approvals[2]:find('checkout') and approvals[2]:find(file,1,true))
eq(git('status','--porcelain=v1'),'')
close(p)
for _,key in ipairs({'<C-x>','<C-v>','<C-t>'}) do
  p,prompt=open('bcommits')
  select(p,initial)
  press(prompt,key)
  assert(p.closed,vim.inspect(messages))
  local w=api.nvim_get_current_win()
  local b=api.nvim_get_current_buf()
  assert(b~=orgbuf)
  eq(api.nvim_buf_get_lines(b,0,-1,false),{'local a = 1','return a'})
  eq(vim.bo[b].filetype,'lua')
  assert(vim.bo[b].modeline==false and vim.bo[b].bufhidden=='wipe')
  local wins=api.nvim_tabpage_list_wins(0)
  eq(#wins,2)
  for _,win in ipairs(wins) do assert(vim.wo[win].diff) end
  if key=='<C-t>' then
    eq(#api.nvim_list_tabpages(),2)
    vim.cmd.tabclose()
  else
    if key=='<C-v>' then assert(api.nvim_win_get_width(w)<vim.o.columns)
    else assert(api.nvim_win_get_height(w)<vim.o.lines-2) end
    api.nvim_win_close(w,true)
    vim.cmd.diffoff()
  end
  close(p)
  eq(api.nvim_get_current_buf(),orgbuf)
end
-- Reject stale confirmations: changing selection while prompting must cancel
-- even when the host returns Run.
p,prompt=open('bcommits')
local saved_confirm=vim.fn.confirm
vim.fn.confirm=function()select(p,initial);return 1 end
press(prompt,'<CR>')
assert(not p.closed)
assert((messages[#messages] or {})[1]=='Git selection changed')
messages[#messages]=nil
vim.fn.confirm=saved_confirm
eq(git('status','--porcelain=v1'),'')
close(p)
local function finish(p)
  wait(function()return not p._git_busy end)
  for _,m in ipairs(messages)do assert(m[2]~=4,m[1])end
end
-- Neither pathspec magic nor a leading dash may escape the selected file.
local literal=':(glob)*'
write(root..'/'..literal,'glob\n')
write(root..'/-new','dash\n')
p,prompt=open('status')
eq(p.manager:num_results(),2)
select(p,literal)
verify_preview(p,'glob')
press(prompt,'<Tab>')
finish(p)
eq(git('diff','--cached','--name-only'),literal)
eq(p:get_selection_row(),1)
select(p,literal)
eq(p:get_selection().status,'A ')
actions.git_staging_toggle(prompt)
finish(p)
eq(git('diff','--cached','--name-only'),'')
eq(p:get_selection_row(),0)
select(p,literal)
eq(p:get_selection().status,'??')
select(p,'-new')
press(prompt,'<Tab>')
finish(p)
eq(git('diff','--cached','--name-only'),'-new')
close(p)
-- Unstage from the fixture command, then remove only files we just created.
git('restore','--staged','--','-new')
assert(vim.fn.delete(root..'/'..literal)==0)
assert(vim.fn.delete(root..'/-new')==0)
eq(git('status','--porcelain=v1'),'')
local attach_calls=0
p,prompt=open('branches',{attach_mappings=function(prompt,map)
  attach_calls=attach_calls+1
  map('n','K',function()return true end)
  return true
end})
eq(attach_calls,1)
eq(p.manager:num_results(),3)
select(p,'feat/topic')
verify_preview(p,'initial')
press(prompt,'<C-d>')
eq(#approvals,3)
assert(not p.closed)
eq(git('rev-parse','--short','feat/topic'),initial)
choice=1
press(prompt,'<C-d>')
finish(p)
wait(function()return p.manager:num_results()==2 end)
eq(git('branch','--list','feat/topic'),'')
close(p)
git('branch','feat/topic',initial)
p,prompt=open('branches')
select(p,'feat/topic')
press(prompt,'<CR>')
finish(p)
eq(git('branch','--show-current'),'feat/topic')
assert(p.closed)
eq(git('rev-parse','--short','HEAD'),initial)
close(p)
git('switch','main')
vim.cmd.edit()
-- Restore v2 body, stash v3 and verify declining and then accepting the apply.
write(file,'local a = 3\nreturn a\n')
git('stash','push','-m','my useful work')
p,prompt=open('stash')
verify_preview(p,'+local a = 3')
choice=2
press(prompt,'<CR>')
eq(git('status','--porcelain=v1'),'')
choice=1
press(prompt,'<CR>')
finish(p)
assert(p.closed)
eq(vim.fn.readfile(file)[1],'local a = 3')
close(p)
git('restore','--','sub/alpha name.lua')
vim.cmd.edit()
p,prompt=open('bcommits')
select(p,initial)
press(prompt,'<CR>')
finish(p)
eq(vim.fn.readfile(file)[1],'local a = 1')
assert(p.closed)
eq(git('diff','--cached','--name-only'),'sub/alpha name.lua')
close(p)
git('restore','--source=HEAD','--staged','--worktree','--','sub/alpha name.lua')
vim.cmd.edit()
eq(git('status','--porcelain=v1'),'')
assert(#approvals>=7)
-- Confirmations default to Cancel and retain context on rejection.
choice=2
p,prompt=open('commits')
select(p,initial)
for _,lhs in ipairs({'<C-r>m','<C-r>s','<C-r>h'}) do
  local n=#approvals
  press(prompt,lhs)
  eq(#approvals,n+1)
  eq(git('rev-parse','--short','HEAD'),second)
  assert(not p.closed)
end
close(p)
git('branch','cleanup-a')
git('branch','cleanup-b')
p,prompt=open('branches',{pattern='refs/heads/cleanup-*'})
eq(p.manager:num_results(),2)
for _,lhs in ipairs({'<C-r>','<C-y>'})do
  local n=#approvals
  press(prompt,lhs)
  eq(#approvals,n+1)
  assert(not p.closed)
end
close(p)
p,prompt=open('branches',{show_remote_tracking_branches=false})
for _,name in ipairs({'cleanup-a','cleanup-b'}) do
  select(p,name)
  actions.add_selection(prompt)
end
eq(#p:get_multi_selection(),2)
press(prompt,'<C-d>')
assert(approvals[#approvals]:find('cleanup-a',1,true) and approvals[#approvals]:find('cleanup-b',1,true))
eq(p.manager:num_results(),4)
choice=1
press(prompt,'<C-d>')
finish(p)
wait(function()return p.manager:num_results()==2 end)
eq(#p:get_multi_selection(),0)
eq(git('branch','--list','cleanup-*'),'')
close(p)
-- A later attach callback may override a Git action, even when built in.
local overridden=false
p,prompt=open('branches',{attach_mappings=function(_,map)
  map('n','<C-d>',function()overridden=true end)
  return true
end})
select(p,'feat/topic')
press(prompt,'<C-d>')
assert(overridden and not p.closed)
eq(git('rev-parse','--short','feat/topic'),initial)
close(p)
-- Branch creation uses the typed prompt when it filters out all results.
p=assert(active(native.git_branches({cwd=sub,default_text='zzz',initial_mode='normal'})))
prompt=api.nvim_get_current_buf()
wait(function()return p.manager and p.manager:num_results()==0 end)
choice=2
press(prompt,'<C-a>')
eq(git('branch','--list','zzz'),'')
choice=1
press(prompt,'<C-a>')
finish(p)
eq(git('branch','--show-current'),'zzz')
close(p)
p,prompt=open('branches')
select(p,'main')
press(prompt,'<C-s>')
finish(p)
eq(git('branch','--show-current'),'main')
close(p)
p,prompt=open('branches')
select(p,'zzz')
local input=vim.fn.input
vim.fn.input=function(question,default)eq(default,'zzz');return 'renamed/fixture' end
actions.git_rename_branch(prompt)
vim.fn.input=input
finish(p)
assert(p.closed)
eq(git('rev-parse','--short','renamed/fixture'),second)
close(p)
-- All tracking refs and config are local to this temporary repository.
git('config','remote.local.url',root)
git('config','remote.local.fetch','+refs/heads/*:refs/remotes/local/*')
git('update-ref','refs/remotes/local/tracked',second)
p,prompt=open('branches')
select(p,'local/tracked')
press(prompt,'<C-t>')
finish(p)
eq(git('branch','--show-current'),'tracked')
eq(git('rev-parse','--abbrev-ref','@{upstream}'),'local/tracked')
close(p)
p,prompt=open('branches')
select(p,'tracked')
eq(p:get_selection().upstream,'local/tracked')
close(p)
git('switch','main')
local built={}
p,prompt=open('commits',{git_command={'git','log','-1','--format=%h %s'},entry_maker=function(line)
  local v=line:match('^%x+')
  local r={value=v,display=function()return 'row '..v end,ordinal='custom'}
  built[#built+1]=r
  return r
end})
eq(#built,1)
assert(built[1]==p:get_selection())
verify_preview(p,'+local a = 2')
close(p)
-- Separate metadata directory: writes must target only this second repo.
local secondary,metadata=parent..'/external',parent..'/metadata'
assert(vim.fn.mkdir(secondary,'p')==1)
git('init','--separate-git-dir',metadata,secondary)
write(secondary..'/own.txt','unrelated\n')
local settings={cwd=secondary,gitdir=metadata,toplevel=secondary,initial_mode='normal'}
p=assert(active(native.git_status(settings)))
prompt=api.nvim_get_current_buf()
wait(function()return p:get_selection()~=nil end)
eq(p:get_selection().path,secondary..'/own.txt')
verify_preview(p,'unrelated')
press(prompt,'<Tab>')
finish(p)
eq(git('--git-dir',metadata,'--work-tree',secondary,'diff','--cached','--name-only'),'own.txt')
eq(git('diff','--cached','--name-only'),'')
close(p)
-- The stock cwd check throws before allocating a prompt. In particular,
-- a non-repository is not a valid empty result set, and no notification
-- or subprocess completion may survive the failed invocation.
local outside=parent..'/not a git directory'
assert(vim.fn.mkdir(outside)==1)
local before=#messages
for _,kind in ipairs({'files','commits','bcommits','bcommits_range','branches','status','stash'}) do
  local ok,why=pcall(native['git_'..kind],{cwd=outside})
  assert(not ok and why:find(outside..' is not a git directory',1,true),vim.inspect({kind,ok,why}))
  eq(api.nvim_get_current_win(),origin)
end
eq(#messages,before)
-- Bare history can be browsed; no file or status pickers.
local bare=parent..'/bare'
git('init','--bare',bare)
for _,kind in ipairs({'git_files','git_status'}) do
  local none,reason=active(native[kind]({cwd=bare}))
  assert(not none)
  eq(messages[#messages],{'[telescope.builtin.'..kind..']: This operation must be run in a work tree',4,'telescope.nvim'})
  messages[#messages]=nil
end
eq(active(native.git_files({cwd=sub,show_untracked=true,recurse_submodules=true})),nil)
eq(messages[#messages],{'[telescope.builtin.git_files]: Git does not support both --others and --recurse-submodules',4,'telescope.nvim'})
messages[#messages]=nil
eq(api.nvim_get_current_win(),origin)
local clean=parent..'/clean'
git('init',clean)
local cleaner=assert(active(native.git_status({cwd=clean,initial_mode='normal'})))
wait(function() return #messages>before end)
eq(messages[#messages],{'[telescope.builtin.git_status]: No changes found',2,'telescope.nvim'})
actions.close(api.nvim_get_current_buf())
eq(api.nvim_get_current_win(),origin)
-- Empty branch filters return without allocating a picker.
eq(active(native.git_branches({cwd=sub,pattern='refs/heads/no-such-branch*'})),nil)
eq(api.nvim_get_current_win(),origin)
vim.cmd.cd(vim.fn.fnameescape(original_dir))
assert(vim.fn.delete(parent,'rf')==0)
print('native Git pickers: 7 sources, 14 action routes, real mappings/refresh, guarded comparisons, two repos OK')
