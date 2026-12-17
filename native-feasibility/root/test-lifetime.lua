-- Test-only reader: rapidly open/close native pickers and verify lifetimes.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local t=require("telescope")
local b=require("telescope.builtin")
local state=require("telescope.state")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
for i=1,70 do vim.fn.writefile({"needle "..i},root..("/sample %02d.txt"):format(i)) end
t.setup({defaults={cache_picker=false,history=false,previewer=false,initial_mode="normal"}})
local original=a.nvim_get_current_win()
local weak=setmetatable({},{__mode="v"})
for i=1,40 do
  local open=i%2==0 and b.live_grep or b.find_files
  local p,err=open_active(open,{cwd=root,default_text=i%2==0 and "needle" or "sample",previewer=false,initial_mode="normal"})
  assert(p,err)
  local prompt,result=p.prompt_win,p.results_win
  if i%3==0 then
    assert(vim.wait(5000,function()return p:get_selection()~=nil end,5))
  end
  p:close()
  assert(a.nvim_get_current_win()==original)
  assert(not a.nvim_win_is_valid(prompt) and not a.nvim_win_is_valid(result))
  assert(not a.nvim_buf_is_valid(p.prompt_bufnr) and not a.nvim_buf_is_valid(p.results_bufnr))
  assert(state.get_status(p.prompt_bufnr).picker==nil)
  weak[i]=p
  p=nil
end
-- A hot fixture loop can keep its temporary locals in LuaJIT trace snapshots
-- independently of Telescope. Discard only that VM test cache before asserting
-- that the plugin itself does not own these closed pickers.
if jit and jit.flush then jit.flush() end
assert(vim.wait(6000,function()
  collectgarbage("collect")
  collectgarbage("collect")
  for _ in pairs(weak) do return false end
  return true
end,10),"closed pickers are retained by the native runtime")
vim.fn.delete(root,"rf")
print("PASS: 40 rapid native open/cancel cycles release windows, buffers, status and picker objects")
