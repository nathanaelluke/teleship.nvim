-- Match highlights are placed natively when both ends of a match are plain
-- ASCII, and by vim.hl.range otherwise. Both must give the same extmarks.
local sorters=require("telescope.sorters")
local pickers=require("telescope.pickers")
local finders=require("telescope.finders")
local actions=require("telescope.actions")
math.randomseed(11)
local parts={"\u{e606} ","src/","é","e\u{301}","日本","\u{1f469}\u{200d}\u{1f4bb}","a\tb","x","README.md","\u{ad}","\1","\xff"," "}
local lines,matches={}, {}
for i=1,200 do
  local out={}
  for j=1,math.random(5) do out[j]=parts[math.random(#parts)] end
  lines[i]=table.concat(out)..i
  local line="  "..lines[i]
  local found={}
  for j=1,math.random(6) do
    local start=math.random(#line)
    found[j]=math.random()<.5 and start or {start=start,finish=math.random(start,#line+1),highlight="Search"}
  end
  matches[line]=found
end
local sorter=sorters.new({
  scoring_function=function() return 1 end,
  highlighter=function(_,_,display) return matches[display] or {} end,
})
vim.o.columns,vim.o.lines=120,240
local picker=pickers.new({previewer=false,layout_config={height=230}},{finder=finders.new_table({results=lines}),sorter=sorter})
local done=false
picker:register_completion_callback(function() done=true end)
picker:find()
assert(vim.wait(5000,function() return done end,1),"no results")
picker:set_prompt("q")
local ns=vim.api.nvim_create_namespace("telescope_matching")
local buf=picker.results_bufnr
assert(vim.wait(5000,function() return #vim.api.nvim_buf_get_extmarks(buf,ns,0,-1,{})>200 end,1),"no highlights")
local function marks(b,space,row)
  local out={}
  for _,m in ipairs(vim.api.nvim_buf_get_extmarks(b,space,{row,0},{row,-1},{details=true})) do
    out[#out+1]=("%d-%d,%d %s %d"):format(m[3],m[4].end_row-row,m[4].end_col,m[4].hl_group,m[4].priority)
  end
  table.sort(out)
  return table.concat(out," ")
end
local scratch,expected=vim.api.nvim_create_buf(false,true),vim.api.nvim_create_namespace("expected")
vim.api.nvim_buf_set_lines(scratch,0,-1,false,vim.api.nvim_buf_get_lines(buf,0,-1,false))
local rows=0
for row,text in ipairs(vim.api.nvim_buf_get_lines(buf,0,-1,false)) do
  local found=matches[text]
  if found and row-1~=picker:get_selection_row() then
    for _,m in ipairs(found) do
      local from,to,group=m,m,"TelescopeMatching"
      if type(m)=="table" then from,to,group=m.start,m.finish,m.highlight end
      vim.hl.range(scratch,expected,group,{row-1,from-1},{row-1,to})
    end
    local want,got=marks(scratch,expected,row-1),marks(buf,ns,row-1)
    assert(got==want,("%q\n got %s\nwant %s"):format(text,got,want))
    rows=rows+1
  end
end
actions.close(picker.prompt_bufnr)
assert(rows>150,"only "..rows.." rows")
print(("PASS: match highlights in %d rows are where vim.hl.range puts them"):format(rows))
