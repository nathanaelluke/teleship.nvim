-- Test-only reader: rapidly open/close native pickers and verify lifetimes.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/helper.lua")
local a=vim.api
local t=require("telescope")
local b=require("telescope.builtin")
local state=require("telescope.state")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
for i=1,70 do vim.fn.writefile({"needle "..i},root..("/sample %02d.txt"):format(i)) end
t.setup({defaults={cache_picker=false,history=false,previewer=false,initial_mode="normal"}})
local original=a.nvim_get_current_win()
local cycles=assert(tonumber(vim.env.TELESHIP_STRESS_CYCLES or "40"))
assert(cycles>=1 and cycles%1==0)
local weak=setmetatable({},{__mode="v"})
local function drained()
  local released=vim.wait(6000,function()
    -- Pending callbacks can create new JIT traces between polls. Drop
    -- VM snapshots before checking Telescope's own references.
    if jit and jit.flush then jit.flush() end
    collectgarbage("collect")
    collectgarbage("collect")
    return next(weak)==nil
  end,10)
  assert(released,"retained closed picker cycles: "..vim.inspect(vim.tbl_keys(weak)))
  assert(#a.nvim_list_wins()==1)
end
local function cycle(i)
  local open=i%2==0 and b.live_grep or b.find_files
  local p,err=open_active(open,{cwd=root,default_text=i%2==0 and "needle" or "sample",previewer=false,initial_mode="normal"})
  assert(p,err)
  local prompt,result=p.prompt_win,p.results_win
  local query=i%2==0 and "needle" or "sample"
  for _,text in ipairs({query.." 3",query,"missing",query.." 5",query}) do
    p:set_prompt(text)
  end
  if i%3==0 then
    assert(vim.wait(5000,function()return p:get_selection()~=nil end,5))
  end
  p:close()
  assert(a.nvim_get_current_win()==original)
  assert(not a.nvim_win_is_valid(prompt) and not a.nvim_win_is_valid(result))
  assert(not a.nvim_buf_is_valid(p.prompt_bufnr) and not a.nvim_buf_is_valid(p.results_bufnr))
  assert(state.get_status(p.prompt_bufnr).picker==nil)
  weak[i]=p
end
for i=1,cycles do
  cycle(i)
  if i%100==0 or i==cycles then
    drained()
    print(("cycles=%d rss=%.1f MiB lua=%.1f MiB"):format(i,vim.uv.resident_set_memory()/2^20,collectgarbage("count")/1024))
  end
end
vim.fn.delete(root,"rf")
print(("PASS: %d rapid native open/cancel cycles release windows, buffers, status and picker objects"):format(cycles))
