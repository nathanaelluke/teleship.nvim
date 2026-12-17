
-- Test-only Git source differential. Never writes a user's checkout.
-- Provide PREVIEW_RUNTIME, UPSTREAM_DIR and PLENARY_DIR.
if not vim.env.MODE then
  local E = vim.env
  local script = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
  local root = vim.fn.tempname() .. " source μ"
  local repo = root .. "/repository with spaces"
  local detached = root .. "/detached worktree"
  local meta = root .. "/detached.git"
  local setup = {
    PATH = E.PATH, HOME = root, GIT_CONFIG_NOSYSTEM = "1",
    GIT_CONFIG_GLOBAL = "/dev/null", GIT_OPTIONAL_LOCKS = "0",
    GIT_AUTHOR_NAME = "Fixture", GIT_AUTHOR_EMAIL = "fixture@example.invalid",
    GIT_COMMITTER_NAME = "Fixture", GIT_COMMITTER_EMAIL = "fixture@example.invalid",
  }
  local function call(cwd, vars, argv)
    local p = vim.system(argv, { cwd = cwd, clear_env = true, env = vars, text = true, timeout = 18000 }):wait()
    assert(p.code == 0 and p.signal == 0, vim.inspect(argv) .. "\n" .. p.stdout .. p.stderr)
    return p.stdout
  end
  local function git(cwd, ...)
    return call(cwd, setup, { "git", "-c", "core.hooksPath=/dev/null", ... })
  end
  local function write(path, ...)
    assert(vim.fn.writefile({ ... }, path) == 0)
  end
  local passed, err = xpcall(function()
    vim.fn.mkdir(repo .. "/level", "p")
    vim.fn.mkdir(detached, "p")
    vim.fn.mkdir(root .. "/detached worktree-copy", "p")
    git(repo, "init", "-q", "-b", "main")
    write(repo .. "/top.txt", "top original")
    write(repo .. "/level/π topic.txt", "level original")
    git(repo, "add", "--", ".")
    git(repo, "commit", "-q", "-m", "first")
    write(repo .. "/level/π topic.txt", "level original", "level latest")
    git(repo, "add", "--", "level")
    git(repo, "commit", "-q", "-m", "level")
    write(repo .. "/top.txt", "top original", "top corresponding")
    git(repo, "add", "--", "top.txt")
    git(repo, "commit", "-q", "-m", "top")
    git(repo, "worktree", "add", "-q", "-b", "linked", root .. "/linked worktree", "HEAD")
    assert(vim.uv.fs_symlink("linked worktree", root .. "/linked shortcut"))
    vim.fn.mkdir(repo .. "/level/special folder", "p")
    write(repo .. "/level/special folder/new #notes.txt", "untracked")
    write(repo .. "/top.txt", "top changed")
    git(detached, "init", "-q", "-b", "main", "--separate-git-dir=" .. meta)
    write(detached .. "/detached α.txt", "detached tracked")
    git(detached, "add", "--", ".")
    git(detached, "commit", "-q", "-m", "detached")
    assert(vim.uv.fs_unlink(detached .. "/.git"))
    local function hash()
      return call(root, setup, { "sha256sum", repo .. "/.git/index", meta .. "/index" })
    end
    local before = hash()
    local function get(mode)
      local dir = root .. "/" .. mode
      local vars = vim.tbl_extend("force", setup, {
        MODE = mode, FIXTURE = root, R = assert(E.PREVIEW_RUNTIME),
        PLENARY_DIR = assert(E.PLENARY_DIR), UPSTREAM_DIR = assert(E.UPSTREAM_DIR),
        XDG_CONFIG_HOME = dir .. "/config", XDG_DATA_HOME = dir .. "/data",
        XDG_CACHE_HOME = dir .. "/cache", XDG_STATE_HOME = dir .. "/state",
      })
      return vim.json.decode(call(root, vars, {
        vim.v.progpath, "--headless", "--noplugin", "-n", "-u", "NONE", "-i", "NONE", "-l", script,
      }))
    end
    local expected, actual = get("stock"), get("native")
    assert(hash() == before, "Git index timestamps/content were rewritten")
    -- Stock accepts an unrelated sibling sharing a textual prefix.
    -- The port deliberately uses a path-component boundary.
    assert(expected["negative-prefix"].open)
    assert(vim.deep_equal(actual["negative-prefix"], {open=false, path=true}))
    expected["negative-prefix"], actual["negative-prefix"] = nil, nil
    local count = 0
    for name, observations in pairs(expected) do
      assert(vim.deep_equal(observations, actual[name]),
        name .. ": " .. vim.inspect({ stock = observations, native = actual[name] }))
      count = count + 1
    end
    assert(count == 12 and count == vim.tbl_count(actual))
  end, debug.traceback)
  vim.fn.delete(root, "rf")
  assert(passed, err)
  print("PASS: 12 Git option/worktree comparisons, hardened sibling rejection, unchanged indexes")
  return
end

local a, E=vim.api,vim.env
local rt=E.R
if E.MODE=='native' then vim.opt.rtp:prepend(rt)
else vim.opt.rtp:prepend(E.PLENARY_DIR);vim.opt.rtp:prepend(E.UPSTREAM_DIR);vim.cmd.runtime('plugin/telescope.lua') end
local project=E.FIXTURE
local testroot=project..'/repository with spaces'
local detached=project..'/detached worktree'
local metadata=project..'/detached.git'
local T=require('telescope')
T.setup{defaults={history=false,cache_picker=false,initial_mode='normal',sorting_strategy='ascending',previewer=false,git_worktrees={{gitdir=metadata,toplevel=detached}}}}
local B,S,A=require('telescope.builtin'),require('telescope.actions.state'),require('telescope.actions')
vim.o.columns,vim.o.lines=142,48
vim.cmd.cd(vim.fn.fnameescape(project))
local origin=a.nvim_get_current_win()
local warnings={}
vim.notify=function(m,l,o) warnings[#warnings+1]={m,l,o and o.title} end
local checks={}
local function run(key,name,opts)
 warnings={}
 local function invoke() return select('#',B[name](opts)) end
 local ok,n=xpcall(invoke,function(s) return tostring(s):gsub('^.-__git%.lua:%d+: ','') end)
 if not ok then
   if key=='negative-prefix' then
    checks[key]={open=false,path=n:find('is not a git directory',1,true)~=nil}
    return
   end
   error(n)
 end
 assert(n==0)
 local prompt=a.nvim_get_current_buf()
 local p=S.get_current_picker(prompt)
 if not p then
  checks[key]={open=false,warnings=warnings}
  return
 end
 local expected=opts._expected or 1
 assert(vim.wait(2000,function()return p.manager and p.manager:num_results()>=expected end,5), key)
 vim.wait(60,function()return false end,5)
 local rows={}
 for i=1,p.manager:num_results() do
 local item=p.manager:get_entry(i)
 rows[i]={value=item.value,ordinal=item.ordinal,filename=item.filename,
       status=item.status,path=item.path and item.path:gsub(vim.pesc(project),'<fixture>') or nil}
 end
 checks[key]={cwd=p.cwd:gsub(vim.pesc(project),'<fixture>'),open=true,num=#rows,rows=rows}
 A.close(prompt)
 assert(a.nvim_get_current_win()==origin and not a.nvim_buf_is_valid(prompt))
end
run('only-cwd','git_files',{cwd=testroot..'/level',use_git_root=false,_expected=1})
run('root-from-cwd','git_files',{cwd=testroot..'/level',_expected=2})
run('untracked-from-cwd','git_files',{cwd=testroot..'/level',show_untracked=true,use_git_root=false,_expected=2})
run('commits-relative','git_commits',{cwd=testroot..'/level',use_git_root=false,_expected=2})
run('commits-override','git_commits',{cwd=testroot,git_command={'git','log','--pretty=oneline','--abbrev-commit','-1'}})
run('ls-nul-override','git_files',{cwd=testroot,git_command={'git','ls-files','-z'},split_char='\0',_expected=2})
run('linked','git_files',{cwd=project..'/linked worktree',_expected=2})
run('symlink','git_files',{cwd=project..'/linked shortcut',_expected=2})
run('detached-worktree','git_files',{cwd=detached,_expected=1})
run('status-untracked-expanded','git_status',{cwd=testroot,_expected=2})
run('status-untracked-folder','git_status',{cwd=testroot,expand_dir=false,_expected=2})
run('invalid-options','git_files',{cwd=testroot,show_untracked=true,recurse_submodules=true})
run('negative-prefix','git_files',{cwd=project..'/detached worktree-copy',_expected=1})
io.write(vim.json.encode(checks)..'\n')

