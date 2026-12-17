-- Tests the low-level picker hooks exercised by existing Telescope extensions.
local a, pickers = vim.api, require "telescope.pickers"
local finders, actions = require "telescope.finders", require "telescope.actions"
local ref = assert(io.open(assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/pickers.lua")):read("*a")
local methods = {}
for key in ref:gmatch("function Picker:([%w_]+)%(") do methods[key]=true end
local function row(v) return { ordinal=v, value=v, display=v } end
local function factory(opts)
  return pickers.new(vim.tbl_extend("force",{
    initial_mode="normal", sorting_strategy="ascending", multi_icon="+", prompt_prefix="λ ",
    cache_picker=false, temp__scrolling_limit=8, finder=finders.new_table{results={"alpha","beta"}}
  },opts or {}))
end
local function content(p)
  return a.nvim_buf_get_lines(p.results_bufnr,0,-1,false)
end
local function eq(a,b) assert(vim.deep_equal(a,b),vim.inspect({expected=b,actual=a})) end
local origin=a.nvim_get_current_win()
local selected, close_count, caught, complete={},0,false,0
local p=factory{
  on_selection_changed=function(t,e)
    assert(t:get_selection()==e)
    selected[#selected+1] = e
  end,
  on_close=function(t)
    assert(t.closed and a.nvim_get_current_win()==origin)
    close_count=close_count+1
  end,
  on_complete={function() caught=true; error("tolerated callback error") end,
    function() complete=complete+1 end},
}
for key in pairs(methods) do
  assert(type(p[key])=='function',key)
end
assert(p:is_done())
assert(select("#", p:find()) == 0, "picker:find returned a value")
assert(not p:is_done() and caught and complete==1)
assert(#selected==1 and selected[1]==p:get_selection())
assert(p.max_results==8 and p.stats.processed==2)
assert(p:get_status_text()==" 2 / 2",p:get_status_text())
assert(p:get_status_text({})=="* 2 / 2")
eq(content(p),{"> alpha","  beta"})
eq(vim.bo[p.prompt_bufnr].buftype,"prompt")
eq(vim.fn.prompt_getprompt(p.prompt_bufnr),"λ ")
a.nvim_feedkeys("", "x", false)
eq(a.nvim_buf_get_lines(p.prompt_bufnr,0,-1,false),{"λ "})
p:set_prompt("你ß")
eq(a.nvim_buf_get_lines(p.prompt_bufnr,0,-1,false),{"λ 你ß"})
p:change_prompt_prefix("▶ ","Title")
eq(p:_get_prompt(),"你ß")
eq(a.nvim_buf_get_lines(p.prompt_bufnr,0,-1,false),{"▶ 你ß"})
p:change_prompt_prefix("")
eq(vim.bo[p.prompt_bufnr].buftype,"")
eq(p:_get_prompt(),"你ß")
p:reset_prompt()
p:set_selection(1)
assert(selected[#selected]==p:get_selection())
local beta=p:get_selection()
p._multi:add(beta)
eq(p:update_prefix(beta,1),">+")
eq(content(p),{"  alpha",">+beta"})
eq(p:get_status_text()," 1 / 2 / 2")
local status=p:get_status_updater(p.prompt_win,p.prompt_bufnr)
status({completed=true})
local marks=a.nvim_buf_get_extmarks(p.prompt_bufnr,a.nvim_get_namespaces().telescope_prompt,0,-1,{details=true})
eq(marks[1][4].virt_text[1],{" 1 / 2 / 2","TelescopePromptCounter"})
p:entry_adder(1,row("third"),1,true)
eq(content(p),{"  third","  alpha",">+beta"})
p:clear_extra_rows(p.results_bufnr)
assert(#content(p)==2)
local done={}
p.sorter:_start("")
local processor=p:get_result_processor(p._find_id,"",function(opts) done[#done+1]=opts.completed end)
processor(row("more"))
assert(p.manager:num_results()==3 and #done==1 and not done[1])
local completion=p:get_result_completor(p.results_bufnr,nil,"",function(opts)done[#done+1]=opts.completed end)
completion()
assert(vim.wait(1000,function()return done[2]end),vim.inspect(done))
p:_next_find_id()
assert(processor(row("stale"))==true and p.manager:num_results()==3)
local stats=p.stats
p:_reset_track()
assert(stats==p.stats and stats.processed==0 and stats.highlights==0)
p:_reset_highlights()
p:recalculate_layout()
p:full_layout_update()
local winopts=p:get_window_options(100,30)
assert(type(winopts)=='table' and winopts.prompt.height>=1)
assert(p:close() and not p:close() and close_count==1)
status()
assert(a.nvim_get_current_win()==origin)
assert(p.window and p.window.winblend~=nil)
local pop, info, border = p:_create_window("", {line=3,col=4,height=3,width=9,title="test",border=true,enter=false})
assert(a.nvim_win_is_valid(pop) and a.nvim_win_is_valid(border))
assert(info.border.win_id==border)
info.border:change_title("next")
a.nvim_win_close(pop,true)
assert(vim.wait(500,function()return not a.nvim_win_is_valid(border)end))
for _,order in ipairs({"ascending","descending"}) do
  local seen, calls = {},0
  local sorter=require("telescope.sorters").new{
    scoring_function=function(_,_,_)return 1 end,
    highlighter=function(_,prompt,text)
      calls=calls+1
      return {{start=1,highlight="Comment"},{start=2,finish=3,highlight="Search"}}
    end}
  local x=factory{sorting_strategy=order,sorter=sorter,default_text="z"}
  assert(select("#", x:find()) == 0, "picker:find returned a value")
  assert(calls>=2 and x.stats.highlights>=4)
  x:highlight_one_row(x.results_bufnr,"z","alpha",x:get_selection_row())
  local spans=a.nvim_buf_get_extmarks(x.results_bufnr,a.nvim_get_namespaces().telescope_matching,0,-1,{details=true})
  for _,v in ipairs(spans) do seen[v[4].hl_group]=true end
  assert(seen.Comment and seen.Search, vim.inspect(spans))
  x:close()
end
print("PASS: native Picker extension methods, callbacks, physical prefixes, counters, highlights and manager hooks")
