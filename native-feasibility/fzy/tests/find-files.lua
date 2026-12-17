-- Test-only differential. Run real searches in both independent Neovims;
-- missing fd/fdfind tooling does not prevent checking their exact argv.
local env, fn = vim.env, vim.fn
local child = env.TELESCOPE_FF_TEST_CHILD == "1"
local root = child and env.TELESCOPE_FF_TEST_ROOT or (fn.tempname() .. " files")
if child then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd("runtime plugin/telescope.lua")
else
  assert(not vim.tbl_contains(vim.opt.rtp:get(), env.UPSTREAM_DIR))
  fn.mkdir(root.."/src","p")
  fn.mkdir(root.."/tests unit","p")
  fn.mkdir(root.."/.hidden","p")
  for _,file in ipairs({"src/alpha.lua","src/beta.txt","src/ignored.lua","tests unit/test.lua","tests unit/test.txt",
      ".hidden/extra.lua","plain | note.txt"}) do
    assert(fn.writefile({"fixture"},root.."/"..file)==0)
  end
  fn.writefile({"ignored.lua"},root.."/.ignore")
end
vim.env.TELESCOPE_FF_TEST_ROOT = root
vim.o.columns, vim.o.lines = 142, 38
require("telescope").setup({})
local builtin = require("telescope.builtin")
local finders, pickers = require("telescope.finders"), require("telescope.pickers")
local state, actions = require("telescope.actions.state"), require("telescope.actions")
local observed = {}
local function rg() return {"rg","--files","--sort","path"} end
local function run(name, options)
  local picker, done
  local inputs=vim.tbl_extend("force",{
    cwd=root, find_command=rg(), initial_mode="normal",previewer=false,disable_devicons=true,
    attach_mappings=function(buf) picker=state.get_current_picker(buf); return true end,
    on_complete={function() done=true end}
  }, options)
  builtin.find_files(inputs)
  assert(vim.wait(5000,function() return picker and done end,5),name.." never completed")
  local entries={}
  for v in picker.manager:iter() do entries[#entries+1] = v.ordinal end
  table.sort(entries)
  observed[name] = entries
  actions.close(picker.prompt_bufnr)
end
run("base", {})
run("hidden", {hidden=true})
run("all", {hidden=true,no_ignore=true,no_ignore_parent=true,follow=true})
run("files", {search_file="alpha"})
run("dirs", {search_dirs={"src","tests unit"}})
run("expanded", {cwd="$TELESCOPE_FF_TEST_ROOT/",search_dirs={"tests unit"}})
run("callback", {find_command=function(opts) assert(opts.search_file=="lua");return rg() end,
    hidden=true,no_ignore=true,search_file="lua", search_dirs={"src","tests unit",".hidden"}})
run("literal", {search_file=" | "})
run("stock", {find_command=false, search_file="test",search_dirs={"tests unit"}})
if fn.executable("find")==1 then
  run("find", {find_command={"find",".","-type","f"}, search_dirs={"src","tests unit"},search_file=".lua"})
end
-- The same entry point with the final spawn intercepted: test exact tokens
-- for all supported search engines without depending on local installation.
local original = {finders.new_oneshot_job,pickers.new}
local captured
finders.new_oneshot_job=function(argv,opts)
  assert(type(opts.entry_maker)=="function")
  captured={argv=vim.deepcopy(argv),cwd=opts.cwd}
  return {}
end
pickers.new=function() return {find=function()end} end
for _,tool in ipairs({"rg","fd","fdfind","find","custom-tool"}) do
  for index,extra in ipairs({
    {},{hidden=true},{follow=true},{search_file="π"},{search_dirs={"src","tests unit"}},
    {search_file="odd *",search_dirs={"$TELESCOPE_FF_TEST_ROOT/src","tests unit"}},
    {hidden=true,no_ignore=true,no_ignore_parent=true,follow=true,search_file="test"},
  }) do
    local argv=tool=="rg" and rg() or tool=="find" and {"find",".","-type","f"} or {tool,"--type","f"}
    if tool == "find" then extra.no_ignore=nil;extra.no_ignore_parent=nil end
    captured=nil
    builtin.find_files(vim.tbl_extend("force",{cwd=root,find_command=argv,previewer=false},extra))
    observed[tool.." argv "..index]=assert(captured,tool.." not captured")
  end
end
finders.new_oneshot_job,pickers.new=unpack(original)
if child then
  fn.writefile({vim.json.encode(observed)},root.."/expected.json")
else
  local test=debug.getinfo(1,"S").source:sub(2)
  local result=vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-l",test},
    {env={TELESCOPE_FF_TEST_CHILD="1",TELESCOPE_FF_TEST_ROOT=root},text=true}):wait(20000)
  assert(result.code==0,result.stderr)
  local expected=vim.json.decode(fn.readfile(root.."/expected.json")[1])
  local issues={}
  for name, oracle in pairs(expected) do
    if not vim.deep_equal(oracle,observed[name]) then
      issues[#issues+1]=name..": "..vim.inspect(oracle).." vs "..vim.inspect(observed[name])
    end
  end
  table.sort(issues)
  fn.delete(root,"rf")
  assert(#issues==0,table.concat(issues,"\n"))
  print(("PASS: %d pinned find_files comparisons across real searches, callbacks and exact argv"):format(vim.tbl_count(expected)))
end
