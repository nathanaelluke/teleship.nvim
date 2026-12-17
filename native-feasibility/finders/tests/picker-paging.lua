-- Native public picker => scheduled native static finder. A query arriving
-- between pages must replace, not interleave with, the previous results.
local api=vim.api
local f=require("telescope.finders")
local pickers=require("telescope.pickers")
require("telescope").setup({defaults={history=false,initial_mode="normal"}})
local n,completed=20017,{}
local raw={}
for i=1,n do raw[i]={ ordinal=tostring(i), display="row "..i, value=i } end
local finder=f.new_table({results=raw,entry_maker=function(entry)return entry end})
local p=pickers.new({finder=finder,previewer=false,sorting_strategy="ascending",cache_picker=false,
  on_complete=function(picker) completed[#completed+1]={picker:_get_prompt(),picker.stats.processed} end})
local function wait(predicate,label) assert(vim.wait(vim.env.SHIP_GC=="stress" and 120000 or 20000,predicate,2),label) end
local start=vim.uv.hrtime()
p:find()
local initial=(vim.uv.hrtime()-start)/1e6
assert(not p._complete and p.stats.processed==1000,"static picker did not schedule after 1000")
local older=p._find_id
p:set_prompt("new")
assert(not p._complete and p.stats.processed==1000 and older~=p._find_id)
local observed
vim.schedule(function() observed=p.stats.processed end)
wait(function()return p._complete end,"replacement not completed")
assert(p.stats.processed==n)
assert(observed and observed<n,"main loop blocked until completion")
assert(vim.deep_equal(completed,{{"new",n}}),vim.inspect(completed))
assert(p:get_selection()==raw[1])
assert(table.concat(api.nvim_buf_get_lines(p.results_bufnr,0,-1,false),"\n"):find("row 1"))
p:set_prompt("aborted")
local abandoned=p.stats
p:close()
local tick=false
vim.schedule(function()tick=true end)
wait(function()return tick end,"close callback did not release")
assert(p.closed and abandoned.processed==1000 and #completed==1,"late results after closing")
print(("PASS: public native picker, 20,017 rows, first 1,000 in %.1f ms, replacement, UI fairness and close cancellation"):format(initial))

-- Warm a real one-shot child through the public Picker. A later edit must
-- replay its original references in pages and must not spawn a second job.
local count=3503
local sources=0
local cache=require("telescope.finders.async_oneshot_finder")({
  fn_command=function()
    sources=sources+1
    return {command="seq",args={"1",tostring(count)}}
  end,
  entry_maker=function(s)return {value=tonumber(s),display="line "..s,ordinal=s}end,
})
completed={}
p=pickers.new({finder=cache,previewer=false,sorting_strategy="ascending",cache_picker=false,
  on_complete=function(picker)completed[#completed+1]={picker:_get_prompt(),picker.stats.processed} end})
p:find()
wait(function()return p._complete end,"one-shot first read did not finish")
assert(p.stats.processed==count and sources==1 and #completed==1)
p:set_prompt("old")
assert(not p._complete and p.stats.processed==999)
local obsolete=p._find_id
p:set_prompt("only")
assert(not p._complete and p.stats.processed==999)
wait(function()return p._complete end,"one-shot replacement did not finish")
assert(p._find_id~=obsolete and sources==1 and p:get_selection()==cache.results[1])
assert(vim.deep_equal(completed,{{"",count},{"only",count}}),vim.inspect(completed))
p:set_prompt("abandoned")
local incomplete=p.stats
p:close()
tick=false
vim.schedule(function()tick=true end)
wait(function()return tick end,"one-shot close callback did not release")
assert(incomplete.processed==999 and #completed==2 and sources==1)
print("PASS: public picker consumed 3,503 job entries, cached 999-row first page, no relaunch or stale results")
