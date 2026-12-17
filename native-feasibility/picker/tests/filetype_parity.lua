-- Run pinned ftplugin scripts and the pure native mount in separate editors.
local a = vim.api
if not arg[1] then
  local script = vim.fn.fnamemodify(debug.getinfo(1,"S").source:sub(2), ":p")
  local function observe(target)
    local file = vim.fn.tempname()
    local p = vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-n","-l",
      script,target,file},{text=true,timeout=10000}):wait()
    assert(p.code==0 and p.signal==0,target..": "..p.stderr..p.stdout)
    local report = vim.json.decode(vim.fn.readfile(file)[1])
    vim.fn.delete(file)
    return report
  end
  local before,after=observe("upstream"),observe("native")
  assert(vim.deep_equal(before,after),vim.inspect({reference=before,actual=after}))
  print("PASS: pinned ftplugin parity on all nine local prompt/results settings with nondefault editor options")
  return
end
if arg[1]=="upstream" then
  vim.opt.runtimepath:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(vim.env.UPSTREAM_DIR))
else
  vim.opt.runtimepath:prepend(assert(vim.env.TELESCOPE_NATIVE_RUNTIME))
  assert(debug.getinfo(require("telescope.pickers").new,"S").what=="C")
end
vim.cmd("filetype plugin on")
vim.cmd("set formatoptions=tcrqj textwidth=92 wrap scrollbind signcolumn=yes scrolloff=7 foldenable")
local origin=a.nvim_get_current_win()
local function inspect(win,keys)
  local t={}
  a.nvim_win_call(win,function()
    for _,key in ipairs(keys)do t[key]=a.nvim_get_option_value(key,{scope="local"})end
  end)
  return t
end
local prompt={"formatoptions","textwidth","wrap","scrollbind","signcolumn"}
local results={"scrolloff","scrollbind","signcolumn","foldenable"}
local prior={inspect(origin,prompt),inspect(origin,results)}
local p=require("telescope.pickers").new({initial_mode="normal",cache_picker=false,previewer=false,
    finder=require("telescope.finders").new_table({results={"one","two"}})})
p:find()
assert(vim.wait(2000,function()return p:get_selection()~=nil end))
local response={inspect(p.prompt_win,prompt), inspect(p.results_win,results)}
-- vim.opt_local normalizes a flag list through an unordered hash table.
local flags=vim.split(response[1].formatoptions,"")
table.sort(flags)
response[1].formatoptions=table.concat(flags)
assert(response[1].formatoptions=="jqr",vim.inspect(response))
local win=p.prompt_win
require("telescope.actions").close(p.prompt_bufnr)
assert(vim.wait(2000,function()return not a.nvim_win_is_valid(win)end))
assert(vim.deep_equal(prior,{inspect(origin,prompt),inspect(origin,results)}),"origin window options changed")
vim.fn.writefile({vim.json.encode(response)},arg[2])
