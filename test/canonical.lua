-- Assertion fixture only. The runtime directory contains compiled Ship .so files.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/helper.lua")
local a=vim.api
local t=require("telescope")
local b=require("telescope.builtin")
assert(debug.getinfo(t.setup,"S").what=="C" and debug.getinfo(b.find_files,"S").what=="C")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"needle"},root.."/first.txt")
vim.fn.writefile({"other"},root.."/second.txt")
t.setup({defaults={initial_mode="normal"},pickers={find_files={cwd=root,default_text="first.txt",previewer=false}}})
assert(vim.fn.exists(":Telescope")==2 and package.loaded.telescope_ship==nil)
local native=open_active(b.find_files,{})
assert(vim.wait(5000,function()
  return native:get_selection() and native:get_selection().filename=="first.txt"
end,5))
native:close()
assert(not a.nvim_buf_is_valid(native.prompt_bufnr))
a.nvim_cmd({cmd="Telescope",args={"find_files","default_text=second.txt"}},{})
local win=a.nvim_get_current_win()
assert(a.nvim_win_get_config(win).relative=="editor")
assert(vim.wait(5000,function()
  local selected=require("telescope.actions.state").get_selected_entry()
  return selected and selected.filename=="second.txt"
end,5))
a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
assert(a.nvim_buf_get_name(0)==root.."/second.txt",a.nvim_buf_get_name(0))
vim.fn.delete(root,"rf")
print("PASS: pure Ship canonical require, setup, command, picker, and file acceptance")

-- get_fzy_sorter scores the stock module natively; a custom fzy_mod goes
-- through Lua. Both must agree with each other and with fzy's own formula.
local sorters=require("telescope.sorters")
local fzy=require("telescope.algos.fzy")
local fast=sorters.get_fzy_sorter()
local routed=sorters.get_fzy_sorter({fzy_mod=setmetatable({},{__index=fzy})})
local function formula(p,l)
  if not fzy.has_match(p,l) then return -1 end
  local s=fzy.score(p,l)
  if s==fzy.get_score_min() then return 1 end
  return 1/(s-fzy.get_score_floor())
end
math.randomseed(7)
local alpha="abcAB/._- xyz"
local function rnd(n)
  local out={}
  for i=1,n do local k=math.random(#alpha) out[i]=alpha:sub(k,k) end
  return table.concat(out)
end
for i=1,20000 do
  local p,l=rnd(math.random(0,4)),rnd(i%500==0 and 1100 or math.random(0,30))
  local x,y,z=fast:scoring_function(p,l),routed:scoring_function(p,l),formula(p,l)
  assert(x==y and x==z,("fzy sorter mismatch %q %q: %s %s %s"):format(p,l,x,y,z))
end
assert(fast:scoring_function("a",nil)==-1 and routed:scoring_function("a",nil)==-1)
local custom=sorters.get_fzy_sorter({fzy_mod={has_match=function() return true end,score=function() return 4 end,get_score_min=function() return 0 end,get_score_floor=function() return 2 end}})
assert(custom:scoring_function("q","w")==0.5,"custom fzy_mod was not consulted")
print("PASS: native fzy sorter matches the Lua-routed path and custom fzy_mod")
