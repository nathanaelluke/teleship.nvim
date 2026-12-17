-- Optional whole-editor differential. Both implementations use the same
-- disposable inputs, separate processes, isolated XDG roots, and no user init.
-- UPSTREAM_DIR=... PLENARY_DIR=... PREVIEW_RUNTIME=... \
--   nvim --headless -u NONE -i NONE -n -l side-effects.lua
local env, api = vim.env, vim.api
local function driver()
  local runtime = assert(env.PREVIEW_RUNTIME, "set PREVIEW_RUNTIME")
  local script = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
  local base = vim.fn.tempname()
  local cwd = base .. "/project with spaces"
  assert(vim.fn.mkdir(cwd, "p") == 1)
  local function run(side, args)
    local file = base .. "/" .. side .. ".json"
    local dir = base .. "/" .. side
    local argv = { vim.v.progpath, "--headless", "-n", "-i", "NONE", "-u", "NONE",
      "--noplugin", "-l", script }
    vim.list_extend(argv, args)
    local vars = {
      PATH = env.PATH, HOME = dir, LANG = env.LANG or "C.UTF-8",
      XDG_CONFIG_HOME = dir .. "/config", XDG_STATE_HOME = dir .. "/state",
      XDG_CACHE_HOME = dir .. "/cache", XDG_DATA_HOME = dir .. "/data",
      GIT_CONFIG_NOSYSTEM = "1", GIT_CONFIG_GLOBAL = "/dev/null",
      GIT_CEILING_DIRECTORIES = base, PREVIEW_TRACE = side, PREVIEW_TRACE_FILE = file,
      PREVIEW_RUNTIME = runtime, UPSTREAM_DIR = assert(env.UPSTREAM_DIR),
      PLENARY_DIR = assert(env.PLENARY_DIR),
    }
    local result = vim.system(argv, { cwd = cwd, env = vars, clear_env = true, text = true, timeout = 40000 }):wait()
    assert(result.code == 0 and result.signal == 0, side .. ": " .. result.stderr .. result.stdout)
    return vim.json.decode(vim.fn.readfile(file)[1])
  end
  local function compare(args)
    local expected, actual = run("stock", args), run("native", args)
    local keys = vim.tbl_keys(vim.tbl_extend("force", expected, actual))
    table.sort(keys)
    local failures = {}
    for _, key in ipairs(keys) do
      if not vim.deep_equal(expected[key], actual[key]) then
        failures[#failures + 1] = ("%s %s: %s"):format(table.concat(args, "/"), key,
          vim.inspect({ stock = expected[key], native = actual[key] }):sub(1, 300))
      end
    end
    assert(#failures == 0, table.concat(failures, "\n"))
    return #keys
  end
  local ok, err = xpcall(function()
    vim.fn.writefile({ "alpha", "beta" }, cwd .. "/first.txt")
    vim.fn.writefile({ "beta", "second" }, cwd .. "/second.txt")
    vim.fn.writefile({ "first line", "second alpha" }, cwd .. "/space#% abc |.txt")
    local states = compare({ "state" })
    assert(states >= 470)
    local actions = 0
    for _, mode in ipairs({ "default", "horizontal", "vertical", "tab" }) do
      for _, kind in ipairs({ "current", "space", "existing", "missing", "blank" }) do
        actions = actions + compare({ mode, "1", kind })
        if mode == "default" then actions = actions + compare({ mode, "0", kind }) end
      end
    end
    assert(actions >= 260)
    print(("PASS: %d editor-state and %d selection observations"):format(states, actions))
  end, debug.traceback)
  vim.fn.delete(base, "rf")
  assert(ok, err)
end

if not env.PREVIEW_TRACE then return driver() end
if env.PREVIEW_TRACE == "stock" then
  vim.opt.rtp:prepend(env.PLENARY_DIR)
  vim.opt.rtp:prepend(env.UPSTREAM_DIR)
  vim.cmd.runtime("plugin/telescope.lua")
else
  vim.opt.rtp:prepend(env.PREVIEW_RUNTIME)
  assert(debug.getinfo(require("telescope").setup, "S").what == "C")
  assert(not pcall(require, "plenary.async"))
end

-- Each selection test starts on a modified, unsaved file. Check where the
-- action lands, whether the original edits survived, and the jump/tag stack.
if arg[1] ~= "state" then
  local a, cwd = api, vim.uv.cwd()
  local tp=require('telescope')
  tp.setup({defaults={history=false,sorting_strategy='ascending',disable_devicons=true,initial_mode='normal'}})
  vim.o.columns=151;vim.o.lines=52;vim.o.hidden=arg[2]=='1'
  vim.cmd.edit('first.txt')
  local orig,origin=a.nvim_get_current_buf(),a.nvim_get_current_win()
  a.nvim_buf_set_lines(orig,0,0,false,{'local unsaved'})
  a.nvim_win_set_cursor(0,{2,2})
  local msg,win_set={},false
  vim.notify=function(message,level)msg[#msg+1]={level,tostring(message):match('[^\n]*')}end
  local act,state=require'telescope.actions',require'telescope.actions.state'
  local direction=arg[1]
  local opts={cwd=cwd,initial_mode='normal',push_cursor_on_edit=true,push_tagstack_on_edit=true,cache_picker=false,previewer=false}
  local case=arg[3]
  local file=case=='current' and 'first.txt' or 'space#% abc |.txt'
  if case=='existing' then
   vim.cmd('vsplit second.txt')
   local other=a.nvim_get_current_win()
   a.nvim_set_current_win(origin)
   opts.get_selection_window=function(s,entry)win_set=true;return other end
  end
  if case=='missing' then
   opts.default_text='no such candidate ZZZZZZ'
  end
  if case=='blank' then
   local p=require'telescope.pickers'.new(opts,{prompt_title='blank',finder=require'telescope.finders'.new_table{results={'blank entry'},entry_maker=function(r)return{display=r,ordinal=r}end}})
   p:find()
  else
   opts.search='alpha'
   opts.search_dirs={cwd..'/'..file}
   require'telescope.builtin'.grep_string(opts)
  end
  local prompt=a.nvim_get_current_buf()
  local p=state.get_current_picker(prompt)
  if p then vim.wait(case=='missing' and 180 or 1400,function()return p:get_selection()~=nil end,5)end
  local ok,err=pcall(act['select_'..direction],prompt)
  vim.wait(45,function()return false end)
  local result={
    ok=ok,err=not ok and tostring(err):match('[^\n]*')or nil, survived=a.nvim_buf_is_valid(prompt),target=vim.fn.expand('%:t'),selectedwin=win_set,
    tabs=#a.nvim_list_tabpages(),wins=#a.nvim_tabpage_list_wins(0),cursor=a.nvim_win_get_cursor(0),
    origtext=a.nvim_buf_is_valid(orig)and a.nvim_buf_get_lines(orig,0,1,false)[1]or '<lost>',
    modified=a.nvim_buf_is_valid(orig) and vim.bo[orig].modified,
    tagstack=vim.fn.gettagstack(origin).length,jumps=#(vim.fn.getjumplist(origin,1)[1] or {}),messages=msg,
  }
  vim.fn.writefile({vim.json.encode(result)},env.PREVIEW_TRACE_FILE)
  if a.nvim_buf_is_valid(prompt)then pcall(act.close,prompt)end
  return
end

-- Repeated opens and closes must preserve window state, options, the search
-- pattern, file contents, focus and alternate buffers, including error paths.
vim.o.columns=160;vim.o.lines=46
vim.o.hlsearch=true;vim.o.incsearch=true;vim.o.autochdir=false;vim.o.hidden=true
vim.o.laststatus=3;vim.o.cmdheight=1
local messages,trace,events={},{},{}
local function rec(key,value) trace[key]=value==nil and vim.NIL or value end
vim.notify=function(message,level,opts) messages[#messages+1]={tostring(message):match('[^\n]*'),level,opts and opts.title} end
local T=require('telescope')
T.setup({defaults={initial_mode='normal',history=false,sorting_strategy='ascending',disable_devicons=true,preview={treesitter=false},cache_picker={num_pickers=8,limit_entries=10,ignore_empty_prompt=false}}})
local B=require('telescope.builtin')
local A=require('telescope.actions')
local S=require('telescope.actions.state')
local St=require('telescope.state')
local function snapshot(key)
 local names={}
 for _,b in ipairs(api.nvim_list_bufs()) do
   if api.nvim_buf_is_valid(b)then
    local name=vim.fn.fnamemodify(api.nvim_buf_get_name(b),':t')
    names[#names+1]=table.concat({name,vim.bo[b].buftype,vim.bo[b].filetype,tostring(vim.bo[b].buflisted),tostring(vim.bo[b].modified)},'|')
   end
 end
 table.sort(names)
 rec(key..'/bufs',names)
 rec(key..'/focus',vim.fn.fnamemodify(api.nvim_buf_get_name(0),':t'))
 rec(key..'/windows',#api.nvim_list_wins())
 rec(key..'/alt',vim.fn.expand('#:t'))
 rec(key..'/tabs',#api.nvim_list_tabpages())
 rec(key..'/cwd',vim.fn.getcwd())
 rec(key..'/cursor',api.nvim_win_get_cursor(0))
 for _,o in ipairs{'laststatus','cmdheight','hlsearch','incsearch','mouse','mousemoveevent','hidden','ignorecase','smartcase','eventignore','shortmess','winminheight','winminwidth'}do rec(key..'/'..o,vim.o[o])end
 rec(key..'/history',vim.fn.histnr('search'))
 rec(key..'/search',vim.fn.getreg('/'))
 rec(key..'/marks',vim.fn.getpos("'x"))
 rec(key..'/mode',vim.fn.mode())
 rec(key..'/qf',vim.fn.getqflist({title=1}).title)
end
vim.cmd.edit('second.txt');vim.cmd.edit('first.txt')
local source=api.nvim_get_current_buf()
api.nvim_buf_set_lines(source,0,0,false,{'local unsaved'})
api.nvim_win_set_cursor(0,{2,2})
vim.fn.setpos("'x",{0,2,1,0})
vim.fn.setreg('/','sentinel')
vim.fn.setqflist({},' ',{title='active fixture',items={{bufnr=source,lnum=2,col=2,text='alpha'}}})
api.nvim_create_autocmd('User',{pattern='Telescope*',callback=function(ev)
 events[#events+1]=ev.match..':'..(ev.data and ev.data.filetype or '')
end})
local function settle(n) vim.wait(n or 50,function()return false end,3)end
snapshot('initial')
local function invoke(key,name,opts)
 local label=key..'/'..name
 events={};messages={}
 local ok,reason=pcall(B[name],opts or {})
 rec(label..'/opened',ok)
 if not ok then rec(label..'/error',tostring(reason):gsub("^.-__git%.lua:%d+: ",""):match('[^\n]*'));return false end
 local prompt=api.nvim_get_current_buf()
 local p=S.get_current_picker(prompt)
 if not p then rec(label..'/empty',true);rec(label..'/messages',messages);return false end
 vim.wait(1000,function()return p:get_selection()~=nil end,4);settle(100)
 local sel=p:get_selection()
 rec(label..'/title',p.prompt_title);rec(label..'/ptitle',p.preview_title);rec(label..'/initial',p.initial_mode)
 rec(label..'/rows',p.manager:num_results())
 rec(label..'/selection',sel and tostring(sel.ordinal) or '<none>')
 rec(label..'/view',#api.nvim_list_wins())
 rec(label..'/qfix',vim.fn.getqflist({title=1}).title)
 rec(label..'/prompt',p:_get_prompt())
 local st=St.get_status(prompt)
 if st.layout.preview then
   local wb=api.nvim_win_get_buf(st.layout.preview.winid)
   rec(label..'/previewft',vim.bo[wb].filetype)
   rec(label..'/previewline',api.nvim_buf_get_lines(wb,0,1,false)[1])
   rec(label..'/previewcursor',api.nvim_win_get_cursor(st.layout.preview.winid))
 end
 A.close(prompt);settle(35)
 rec(label..'/events',events)
 rec(label..'/messages',messages)
 rec(label..'/stale',S.get_current_picker(prompt)~=nil)
 rec(label..'/alive',api.nvim_buf_is_valid(prompt))
 snapshot(label..'/closed')
 return true
end
invoke('a','find_files',{default_text='first',find_command={'rg','--files','--sort','path'}})
invoke('b','resume',{})
invoke('c','buffers',{default_text='first'})
invoke('d','grep_string',{search='alpha',additional_args={'--sort','path'}})
invoke('e','live_grep',{default_text='alpha',additional_args={'--sort','path'}})
invoke('f','current_buffer_fuzzy_find',{default_text='alpha'})
invoke('g','quickfix',{})
invoke('h','loclist',{})
invoke('i','oldfiles',{})
invoke('j','commands',{default_text='Telescope'})
invoke('k','diagnostics',{})
invoke('l','git_status',{})
invoke('m','quickfixhistory',{})
invoke('n','buffers',{previewer=false})
rec('end.text',api.nvim_buf_get_lines(source,0,-1,false))
vim.fn.writefile({vim.json.encode(trace)},env.PREVIEW_TRACE_FILE)
