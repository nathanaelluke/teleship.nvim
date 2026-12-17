-- Paired, independent Neovim processes. Inspect real picker instances from
-- action state, not the return value. No mocked action or finder pipeline.
local env,fn,a = vim.env,vim.fn,vim.api
local child = env.TELESCOPE_EDITOR_CASE == "reference"
local root = child and env.TELESCOPE_EDITOR_DIR or fn.tempname().." editor"
if child then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd("runtime plugin/telescope.lua")
else
  assert(not vim.tbl_contains(vim.opt.rtp:get(), env.UPSTREAM_DIR))
  fn.mkdir(root,"p")
  for _,name in ipairs({"one.txt","two.txt","beta.txt","alpha.txt"}) do
    assert(fn.writefile({"start", "hello again", "", "after blank", "final"},root.."/"..name)==0)
  end
end
vim.o.columns,vim.o.lines = 142,38
require("telescope").setup({})
local builtin,actions,state=require("telescope.builtin"),require("telescope.actions"),require("telescope.actions.state")
local cfg=require("telescope.config").values
local original_preview=cfg.grep_previewer
local preview_calls=0
cfg.grep_previewer=function(opts) preview_calls=preview_calls+1;return original_preview(opts) end
local observed={}
local function edit(name)
  a.nvim_cmd({cmd="edit",args={root.."/"..name},magic={file=false,bar=false}},{})
end
local function open(name,opts)
  local p,complete
  local params=vim.tbl_extend("force",{
    cwd=root,initial_mode="normal",previewer=false,disable_devicons=true,
    attach_mappings=function(buf) p=state.get_current_picker(buf);return true end,
    on_complete={function()complete=true end},
  },opts)
  builtin[name](params)
  assert(vim.wait(4500,function() return p and complete end,5),"no completion from "..name)
  return p
end
for _,name in ipairs({"one.txt","two.txt","beta.txt","alpha.txt"}) do edit(name) end
-- Stable host timestamps, including a tie. Wall-clock times would otherwise
-- produce a race when the two child processes straddle a second boundary.
local getbufinfo = fn.getbufinfo
fn.getbufinfo=function(...)
  local list=getbufinfo(...)
  for _,v in ipairs(list) do v.lastused=({5,7,8,7})[v.bufnr] or 0 end
  return list
end
local function reverse(a,b) return a>b end
for _,case in ipairs({
  {"base",{}},{"select",{select_current=true}},{"lastused",{sort_lastused=true}},
  {"alternate",{sort_lastused=true,ignore_current_buffer=true}},
  {"mru",{sort_mru=true}},{"reverse",{sort_buffers=reverse}},
  {"combined",{sort_mru=true,sort_buffers=reverse,select_current=true}},
  {"explicit",{sort_lastused=true,default_selection_index=3}},
}) do
  local p=open("buffers",case[2])
  local order={}
  for entry in p.manager:iter() do order[#order+1]=entry.bufnr end
  local info={order=order,selected=p:get_selection().bufnr}
  for _,mode in ipairs({"n","i"}) do
    local maps=a.nvim_buf_get_keymap(p.prompt_bufnr,mode)
    info[mode]=vim.tbl_contains(vim.tbl_map(function(item) return item.lhs end,maps),"<M-d>")
  end
  observed["buffer "..case[1]]=info
  actions.close(p.prompt_bufnr)
end
fn.getbufinfo=getbufinfo
for _,kind in ipairs({"oldfiles","buffers","current_buffer_fuzzy_find"}) do
  for _,action in ipairs({"select_default","select_horizontal","select_vertical","select_tab"}) do
    vim.cmd("silent! tabonly");vim.cmd("silent! only")
    edit("beta.txt");edit("alpha.txt")
    a.nvim_win_set_cursor(0,{1,0})
    local query=kind=="oldfiles" and "beta.txt:2:3" or kind=="buffers" and "beta.txt" or "again"
    local p=open(kind,{default_text=query})
    local entry=p:get_selection()
    if entry then actions[action](p.prompt_bufnr) else actions.close(p.prompt_bufnr) end
    vim.wait(15)
    local row={selected=(entry~=nil),file=fn.fnamemodify(a.nvim_buf_get_name(0),":t"),
      tabs=#a.nvim_list_tabpages(),windows=#a.nvim_tabpage_list_wins(0),shape=fn.winlayout()[1]}
    row.cursor=a.nvim_win_get_cursor(0)
    observed[kind.." "..action]=row
  end
end
vim.cmd("silent! tabonly");vim.cmd("silent! only");edit("alpha.txt")
local sort=require('telescope.sorters').get_fzy_sorter({})
sort.highlighter=function(_,_,_)return {{start=9,finish=9},{start=4,finish=4}} end
local p=open("current_buffer_fuzzy_find",{default_text="again",sorter=sort})
actions.select_default(p.prompt_bufnr)
vim.wait(20)
observed.custom_highlighter=a.nvim_win_get_cursor(0)
local filtered=open("current_buffer_fuzzy_find",{skip_empty_lines=true,default_text="after"})
observed.original_index=filtered:get_selection().index
actions.close(filtered.prompt_bufnr)
observed.preview_calls=preview_calls
local notify=vim.notify
vim.notify=function(msg,level,opts)
  observed.empty_note={msg,level,opts and opts.title}
end
local empty
builtin.buffers({cwd=root.."/not-present",previewer=false,initial_mode="normal",
  attach_mappings=function(n)empty=state.get_current_picker(n);return true end})
observed.empty_window=empty~=nil
if empty then actions.close(empty.prompt_bufnr) end
vim.notify=notify
if child then
  fn.writefile({vim.json.encode(observed)},root.."/reference.json")
else
  local script=debug.getinfo(1,"S").source:sub(2)
  local result=vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-l",script},
    {env={TELESCOPE_EDITOR_CASE="reference",TELESCOPE_EDITOR_DIR=root},text=true}):wait(30000)
  assert(result.code==0,result.stderr)
  local expected=vim.json.decode(fn.readfile(root.."/reference.json")[1])
  local failures={}
  for name,v in pairs(expected) do
    if not vim.deep_equal(v,observed[name]) then failures[#failures+1]=name..": "..vim.inspect(v).." vs "..vim.inspect(observed[name]) end
  end
  table.sort(failures)
  fn.delete(root,"rf")
  assert(#failures==0,table.concat(failures,"\n"))
  print(("PASS: %d original editor picker comparisons, buffer options, maps, file coordinates and all selection modes"):format(vim.tbl_count(expected)))
end
