-- All repository mutations are exclusively in a new, isolated disposable repo.
local api=vim.api
local native=require('telescope_native_git_test')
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
write(file,'local a = 3\nreturn a\n')
git('stash','push','-m','my useful work')
write(file,'local a = 4\nreturn a\n')
git('mv','--','first.txt','renamed.txt')
write(sub..'/untracked ; $x.txt','untracked\n')
local baseline=git('status','--porcelain=v1','-z')
local function source(kind,opts)
  local cfg,rows=native.source(kind,vim.tbl_extend('force',{cwd=sub},opts or {}))
  assert(cfg,rows)
  assert(type(rows)=='table')
  return cfg,rows
end
local cfg,all=source('files')
eq(cfg.cwd,root);eq(cfg.prompt_title,'Git Files');eq(#all,3)
local by={}
for _,r in ipairs(all) do by[r.value]=r end
assert(by['-special\npath'] and by['sub/alpha name.lua'],vim.inspect(by))
eq(by['sub/alpha name.lua'].path,file)
cfg,all=source('files',{show_untracked=true,use_git_root=false})
eq(cfg.cwd,sub);eq(#all,2)
local no,reason=native.source('files',{cwd=root,show_untracked=true,recurse_submodules=true})
assert(not no and reason:find('recurse'),reason)
no,reason=native.source('files',{cwd=parent})
assert(not no and reason:find('git'),reason)
local raw={}
cfg,all=source('files',{entry_maker=function(row)
  raw[#raw+1]=row
  if row:find('alpha') then return {value='special',display='custom',ordinal='custom'} end
end})
eq(#raw,3);eq(#all,1);eq(all[1].value,'special')
cfg,all=source('commits')
eq(cfg.prompt_title,'Git Commits')
eq(#all,2);eq(all[1].value,second);eq(all[2].value,initial)
eq(all[1].msg,'change first line')
eq(all[1].ordinal,second..' change first line')
cfg,all=source('bcommits',{current_file=file})
eq(#all,2);eq(all[1].current_file,file)
cfg,all=source('range',{current_file=file,from=2,to=1})
eq(#all,2);eq(all[1].current_file,file)
cfg,all=source('status')
eq(#all,3)
local statuses={}
for _,r in ipairs(all)do statuses[r.status]=r end
eq(statuses['R '].previous,'first.txt')
eq(statuses['R '].path,root..'/renamed.txt')
eq(statuses[' M'].value,'sub/alpha name.lua')
eq(statuses['??'].value,'sub/untracked ; $x.txt')
cfg,all=source('branches')
eq(#all,3)
local refs={}
for _,r in ipairs(all) do
  refs[r.name]=r
  local label,marks=r:display()
  assert(type(label)=='string' and label:find(r.name,1,true),label)
  assert(type(marks)=='table')
end
eq(refs.main.head,'*');eq(refs['origin/demo'].refname,'refs/remotes/origin/demo')
cfg,all=source('branches',{show_remote_tracking_branches=false})
eq(#all,2)
cfg,all=source('stash')
eq(#all,1);eq(all[1].value,'stash@{0}');eq(all[1].branch_name,'main');eq(all[1].commit_info,'my useful work')
local P=require('telescope.previewers')
local function preview(name,row,predicate,options)
  local placeholder=api.nvim_create_buf(false,true)
  local win=api.nvim_open_win(placeholder,false,{relative='editor',row=0,col=0,width=70,height=12})
  local err
  local p=P[name].new(vim.tbl_extend('force',{cwd=root,on_error=function(e)err=e end},options or {}))
  p:preview(row,{layout={preview={winid=win}}})
  local function read()return api.nvim_buf_get_lines(p.state.bufnr,0,-1,false)end
  local function test()return predicate(table.concat(read(),'\\n'),p.state.bufnr)end
  assert(vim.wait(1800,test,5),name..' '..vim.inspect({err=err,lines=read()}))
  p:teardown()
  if api.nvim_win_is_valid(win)then api.nvim_win_close(win,true)end
end
local function has(pat)return function(text)return text:find(pat,1,true)~=nil end end
local function painted(pat)
  return function(text,b)
    local ns=api.nvim_create_namespace('telescope.previewers')
    local m=api.nvim_buf_get_extmarks(b,ns,0,-1,{details=true})
    return #m>0 and has(pat)(text)
  end
end
preview('git_branch_log',refs.main,painted('change first line'))
preview('git_stash_diff',all[1],has('+local a = 3'))
preview('git_commit_diff_to_parent',{value=initial},has('+local a = 1'))
preview('git_commit_diff_to_parent',{value=second},has('+local a = 2'))
preview('git_commit_diff_to_head',{value=initial},has('+local a = 2'))
preview('git_commit_message',{value=second},painted('change first line'))
preview('git_commit_diff_as_was',{value=second},has('local a = 2'),{current_file=file})
preview('git_file_diff',statuses[' M'],has('+local a = 4'))
preview('git_file_diff',statuses['??'],has('untracked'))
eq(git('status','--porcelain=v1','-z'),baseline)
assert(vim.fn.delete(parent,'rf')==0)
print('native Git sources: seven pickers, worktree/cwd, custom maker, NUL paths, rename, ranges, remote branches and stash OK')
