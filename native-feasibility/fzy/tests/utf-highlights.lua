-- Paired executable fixture: the native process never has upstream on rtp.
local api, env = vim.api, vim.env
local reference = env.TELESCOPE_UTF_REFERENCE
if reference then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd("runtime plugin/telescope.lua")
else
  assert(not vim.tbl_contains(vim.opt.rtp:get(),env.UPSTREAM_DIR))
  assert(debug.getinfo(require("telescope").setup,"S").what=="C")
end
require('telescope').setup({})
vim.o.lines,vim.o.columns=56,176
local state=require('telescope.actions.state')
local actions=require('telescope.actions')
local finders=require('telescope.finders')
local labels={
 "資料.lua","設計/資料.md","noél/déjà.txt","Noël/déjà.txt","éclair.txt","éclair.txt",
 "🧑‍🚀-job.txt","👩‍🔬_status.md","🎵⚡/jack.ogg","ascii/file.dll","a B%_[].md","flags/🇺🇸.txt",
 "a/mañana.o","a/mañ-aná.o","あ/⛄.txt","नमस्ते/世界.txt","file.txt","File.txt",
 "file.md","repeated.file.txt","a/b","aa/b","aab","📂🎵.txt","space file.txt"
}
local items={}
for i,s in ipairs(labels) do items[i]={ordinal=s,value=s,display=s} end
local checks={}
for _,order in ipairs({"ascending","descending"}) do
 for _,query in ipairs({"","é","é","資料","設資","JACK","🎵","👩","👩‍🔬","⚡J","🇺","🇺🇸","⛄","नम","txt","%.","f","file","fi.txt"," ","🚀","missing"}) do
  local done,n=0,nil
  local p=require('telescope.pickers').new({
    default_text=query,prompt_prefix="🦖 λ ",selection_caret="» ",
    initial_mode="normal",sorting_strategy=order,previewer=false,cache_picker=false,layout_strategy="vertical"
  },{
    finder=finders.new_table{results=items,entry_maker=function(x)return vim.tbl_extend("force",{},x) end},
    sorter=require('telescope.config').values.generic_sorter({}),
    attach_mappings=function(buf)n=buf;return true end,
    on_complete={function()done=done+1 end},
  })
  p:find()
  assert(vim.wait(3000,function()return done>0 end,3),order.."/"..query.." failed")
  assert(p==state.get_current_picker(n))
  local result={ordinals={},drawn={},marks={},raw=p:_get_prompt()}
  for row in p.manager:iter() do result.ordinals[#result.ordinals+1]=row.ordinal end
  local selected=p:get_selection()
  result.selected=selected and selected.ordinal or false
  for _,line in ipairs(api.nvim_buf_get_lines(p.results_bufnr,0,-1,false)) do
    if line~="" then result.drawn[#result.drawn+1]=line end
  end
  local ns=assert(api.nvim_get_namespaces().telescope_matching)
  local all=api.nvim_buf_get_extmarks(p.results_bufnr,ns,0,-1,{details=true})
  local lines=api.nvim_buf_get_lines(p.results_bufnr,0,-1,false)
  for _,m in ipairs(all) do
   if m[4].hl_group=="TelescopeMatching" then
    result.marks[#result.marks+1]={
      line=lines[m[2]+1],lo=m[3],hi=m[4].end_col,rows=m[4].end_row-m[2],priority=m[4].priority,
      fragment=(lines[m[2]+1] or ""):sub(m[3]+1,m[4].end_col):gsub("[\x80-\xff]",function(s)return ("%02x"):format(s:byte()) end)
    }
   end
  end
  table.sort(result.marks,function(a,b)
    if a.line~=b.line then return a.line<b.line end
    if a.lo~=b.lo then return a.lo<b.lo end
    if a.hi~=b.hi then return a.hi<b.hi end
    if a.rows~=b.rows then return a.rows<b.rows end
    return a.priority<b.priority
  end)
  local key=order..":"..query
  checks[key]=result
  actions.close(n)
 end
end
if reference then
  io.stdout:write(vim.json.encode(checks),"\n")
  return
end
local here=debug.getinfo(1,"S").source:sub(2)
local result=vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-l",here},
  {text=true,env={TELESCOPE_UTF_REFERENCE="1"}}):wait(30000)
assert(result.code==0, result.stderr)
local pinned=vim.json.decode(result.stdout)
local discrepancies,count={},0
for query,row in pairs(pinned) do
  for k,v in pairs(row) do
    count=count+1
    if not vim.deep_equal(checks[query][k],v) then discrepancies[#discrepancies+1]=query.." "..k end
  end
end
table.sort(discrepancies)
assert(#discrepancies==0,("mismatches %d/%d: %s"):format(#discrepancies,count,table.concat(discrepancies,", ")))
print(("PASS: %d pinned observations for UTF-8 scores, rendered spans, caret replacement and initial selection"):format(count))

