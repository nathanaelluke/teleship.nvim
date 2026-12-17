-- Combined extension differential. Each clean editor uses exactly one
-- Telescope runtime, with real fzf-native, file-browser, ui-select and rg.
local a,env=vim.api,vim.env
if env.SHIP_BUNDLE_CHILD ~= "yes" then
  local script=vim.fn.fnamemodify(debug.getinfo(1,"S").source:sub(2),":p")
  local root=vim.fn.tempname().." source µ"
  local function observe(path,loader)
    local dest=vim.fn.tempname()
    local child=vim.system({
      vim.v.progpath,"--headless","--clean","-n","-i","NONE",
      "--cmd","lua vim.opt.rtp:prepend(vim.env.PLENARY_DIR); vim.opt.rtp:prepend(vim.env.SHIP_BUNDLE_RUNTIME)",
      "-c","lua local ok,e=pcall(dofile,vim.env.SHIP_BUNDLE_SCRIPT); if not ok then print(e); vim.cmd('cquit') end",
      "-c","qa!",
    }, {text=true,env={SHIP_BUNDLE_CHILD="yes",SHIP_BUNDLE_RUNTIME=path,SHIP_BUNDLE_SCRIPT=script,
      SHIP_BUNDLE_LOADER=loader,SHIP_BUNDLE_OUTPUT=dest,SHIP_BUNDLE_DIR=root}}):wait(20000)
    assert(child.code==0 and child.signal==0,child.stderr..child.stdout)
    local trace=vim.fn.readfile(dest)
    vim.fn.delete(dest)
    assert(#trace>=17 and trace[#trace]:match("^done/two%.txt/3/2/1$"),vim.inspect(trace))
    return trace
  end
  local ok,err=xpcall(function()
    for _,loader in ipairs({"no","yes"}) do
      local prior=observe(assert(env.UPSTREAM_DIR),loader)
      local result=observe(assert(env.TELESCOPE_TEST_RTP),loader)
      assert(vim.deep_equal(prior,result),vim.inspect({upstream=prior,actual=result}))
    end
  end,debug.traceback)
  vim.fn.delete(root,"rf")
  assert(ok,err)
  print("PASS: combined fzf-native, file browser, ui-select, grep/refine, user mappings, marks and resume with vim.loader on and off")
  return
end
if env.SHIP_BUNDLE_LOADER=="yes" then vim.loader.enable() end
for _,dir in ipairs({assert(env.FZF_DIR),assert(env.FILE_BROWSER_DIR),assert(env.TELESCOPE_UI_ROOT)})do
  vim.opt.rtp:append(dir)
end
vim.o.columns=165; vim.o.lines=49
local out={}
local function log(...)
  local args={...}
  for i,x in ipairs(args)do args[i]=tostring(x)end
  out[#out+1]=table.concat(args,"/")
end
local root=assert(env.SHIP_BUNDLE_DIR)
vim.fn.mkdir(root..'/folder',"p")
for _,v in ipairs({"one note.txt","two.txt","folder/Blue.txt","Blue second.md","three.txt","ignore.xyz"})do
  vim.fn.writefile({"First match",v,"visible match","Third line"},root..'/'..v)
end
vim.cmd.cd(vim.fn.fnameescape(root))
local t=require'telescope'
local actions=require'telescope.actions'
local ast=require'telescope.actions.state'
local builtin=require'telescope.builtin'
local mapruns=0
local function inspect(buf)
  local p=assert(ast.get_current_picker(buf))
  log('custom',p:get_selection().value,p:_get_prompt())
  mapruns=mapruns+1
end
local function hook(buf,map)
  assert(ast.get_current_picker(buf))
  map('n','<F8>',inspect)
  return true
end
t.setup({
 defaults={initial_mode="normal",history=false,layout_strategy='vertical',
   sorting_strategy='ascending',layout_config={width=0.7,height=0.6,vertical={prompt_position="top"}},
   file_ignore_patterns={"%.xyz$"},path_display={"tail"},cache_picker={num_pickers=4,limit_entries=60},
   mappings={n={['<F7>']=inspect}}},
 pickers={find_files={theme='dropdown',previewer=false,attach_mappings=hook},live_grep={previewer=false}},
 extensions={fzf={fuzzy=true,override_file_sorter=true,override_generic_sorter=true},
   ["ui-select"]={require("telescope.themes").get_dropdown({initial_mode="normal",previewer=false})},
   file_browser={use_fd=false,git_status=false,initial_mode='normal',previewer=false}}
})
for _,name in ipairs({'fzf','ui-select','file_browser'}) do
  local ext=t.load_extension(name)
  log("extension",name,type(ext),rawequal(t.extensions[name],ext))
end
local function wait(label,pred)
  assert(vim.wait(4000,pred,5),label)
end
local function current()
  local p
  wait('picker',function()
    p=ast.get_current_picker(a.nvim_get_current_buf())
    return p and p.manager and p:get_selection()
  end)
  return p
end
local function ready(p,expected)
  wait('count '..expected,function()return p.manager and p.manager:num_results()==expected and p:get_selection()end)
end
local function key(p,lhs)
  for _,m in ipairs(a.nvim_buf_get_keymap(p.prompt_bufnr,'n'))do
    if m.lhs==lhs then return m.callback()end
  end
  error('missing map '..lhs)
end
local function snap(name,p)
  local entries={}
  for e in p.manager:iter() do entries[#entries+1]=tostring(e.filename or e.value):gsub(vim.pesc(root),'<cwd>') end
  table.sort(entries)
  log(name,p.prompt_title,p.layout_strategy,p.sorting_strategy,p:_get_prompt(),p:get_selection_row(),#p:get_multi_selection(),table.concat(entries,';'))
end
local function close(p)
  local buf=p.prompt_bufnr
  actions.close(buf)
  wait('close',function()return #a.nvim_list_wins()==1 end)
end
local function run()
  vim.cmd[[Telescope find_files default_text=blue]]
  local p=current()
  ready(p,2)
  snap('files',p);key(p,'<F7>');key(p,'<F8>')
  actions.toggle_selection(p.prompt_bufnr)
  snap('marked',p);close(p)
  vim.cmd("Telescope resume")
  p=current();ready(p,2);snap('resume',p);key(p,'<F8>')
  p:set_prompt("one !blue");ready(p,1)
  snap("refine",p)
  key(p,'<CR>')
  wait('accepted file',function()return vim.fn.expand('%:t')=='one note.txt'end)
  log("opened",vim.fn.expand('%:t'),mapruns)
  local chosen
  local items={{name="Red",n=1},{name="Green",n=2}}
  vim.ui.select(items,{prompt="Choose:",format_item=function(item)return item.name end},function(v,i)
    chosen={v==items[i],i}
  end)
  p=current();ready(p,2);p:set_selection(p:get_row(2));key(p,'<CR>');wait('selected',function()return chosen~=nil end)
  log("ui",chosen[1],chosen[2])
  t.extensions.file_browser.file_browser({path=root,cwd=root,default_text="folder"})
  p=current();snap("browser",p)
  actions.select_default(p.prompt_bufnr)
  wait("nested",function()return p.finder.path==root.."/folder" and p.manager:num_results()==2 end)
  p:set_prompt('Blue')
  ready(p,1)
  snap("nested",p)
  actions.select_default(p.prompt_bufnr)
  wait("selected child",function()return vim.fn.expand('%:t')=='Blue.txt'end)
  vim.cmd[[Telescope live_grep default_text=visible]]
  p=current();ready(p,5)
  snap("grep",p);actions.to_fuzzy_refine(p.prompt_bufnr)
  wait("refined",function()return p:_get_prompt()=="" end)
  p:set_prompt('two')
  ready(p,1)
  snap("grep refined",p);key(p,"<CR>")
  wait("selected grep",function()return vim.fn.expand('%:t')=='two.txt'end)
  log("done",vim.fn.expand('%:t'),vim.fn.line('.'),vim.fn.col('.'),#a.nvim_list_wins())
end
run()
vim.fn.writefile(out,assert(env.SHIP_BUNDLE_OUTPUT))
