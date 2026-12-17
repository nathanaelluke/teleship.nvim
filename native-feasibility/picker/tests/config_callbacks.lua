-- Require config before the picker, as a Lazy spec / init.lua commonly does.
local api=vim.api
local conf=require("telescope.config")
local keys={"get_status_text","tiebreak","get_selection_window"}
local stock={}
for _,key in ipairs(keys)do
  local f=conf.values[key]
  assert(type(f)=="function" and debug.getinfo(f,"S").what=="C",key)
  stock[key]=f
end
assert(stock.get_selection_window()==0)
assert(stock.tiebreak({ordinal="aa"},{ordinal="aaa"},"x"))
assert(not stock.tiebreak({ordinal="é"},{ordinal="aa"},"x"))
local model={get_multi_selection=function()return {"a","b"}end,
    stats={processed=5,filtered=2},prompt_win=api.nvim_get_current_win(),prompt_prefix="🔎 "}
assert(stock.get_status_text(model,{completed=false})=="* 2 / 3 / 5")
assert(stock.get_status_text(model,{completed=true})==" 2 / 3 / 5")
local counts={counter=0,tie=0,window=0}
local opts={
  get_status_text=function(t,o)
    counts.counter=counts.counter+1
    assert(t.prompt_win and o.completed~=nil)
    return "external status"
  end,
  tiebreak=function(a,b,q)
    assert(q=="t" and a.ordinal and b.ordinal)
    counts.tie=counts.tie+1
    return true
  end,
  get_selection_window=function(t,e)
    counts.window=counts.window+1
    assert(t.closed and e==t:get_selection())
    return t.original_win_id
  end
}
require("telescope").setup{defaults=opts}
local picked
local p=require("telescope.pickers").new({
  finder=require("telescope.finders").new_table({results={"true","two","test"}}),
  default_text="t",initial_mode="normal",history=false,cache_picker=false,
  sorter=require("telescope.sorters").new{scoring_function=function()return 0.5 end},
  on_select=function(e)picked=e end,
})
for _,k in ipairs(keys)do assert(conf.values[k]==opts[k] and p[k]==opts[k],k) end
p:find()
assert(counts.counter>0 and counts.tie>0,vim.inspect(counts))
local marks=api.nvim_buf_get_extmarks(p.prompt_bufnr,api.nvim_get_namespaces().telescope_prompt,0,-1,{details=true})
assert(marks[1][4].virt_text[1][1]=="external status")
require("telescope.actions").select_default(p.prompt_bufnr)
assert(counts.window==1 and picked==p:get_selection())
conf.clear_defaults()
conf.set_defaults({})
for _,k in ipairs(keys)do assert(type(conf.values[k])=="function" and conf.values[k]~=opts[k],k) end
print("PASS: config-first status, tiebreak and selection callbacks, override identity, invocation and restoration")
