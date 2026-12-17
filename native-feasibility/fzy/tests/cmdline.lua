local a=vim.api
vim.o.lines,vim.o.columns=50,155
local plug="<Plug>(TelescopeFuzzyCommandSearch)"
local function binding()
  for _,map in ipairs(a.nvim_get_keymap("c")) do
    if map.lhs==plug then return map end
  end
end
assert(vim.g.loaded_telescope==nil and not binding())
local mod=require("telescope")
assert(vim.g.loaded_telescope==1)
local map=assert(binding())
assert(map.noremap==1 and map.silent==1 and map.expr==1)
assert(type(map.callback)=="function" and debug.getinfo(map.callback).what=="C")
mod.setup({defaults={initial_mode="normal"},pickers={command_history={previewer=false}}})
a.nvim_set_keymap("c","<F6>",plug,{noremap=false,silent=true})
local original=a.nvim_get_current_win()
local function invoke(text)
  a.nvim_feedkeys(":"..text..vim.keycode("<F6>"),"x",false)
  local picker
  assert(vim.wait(3000,function()
    picker=require("telescope.actions.state").get_current_picker(a.nvim_get_current_buf())
    return picker and picker:get_selection()~=nil
  end,5))
  assert(picker.prompt_title=="Command History",picker.prompt_title)
  assert(picker._query_text==text,vim.inspect(picker._query_text))
  assert(not vim.g.command_executed)
  return picker
end
-- The mapping must not reinterpret brackets, quotes, backslashes, pipes or
-- multibyte text as code, even if a candidate has the same command text.
local hostile=[[echo "α ]=] \' " | let g:command_executed = 1]]
vim.fn.histadd("cmd",hostile)
local p=invoke(hostile)
assert(p:get_selection().value==hostile)
require("telescope.actions").close(p.prompt_bufnr)
assert(p.closed and a.nvim_get_current_win()==original and not vim.g.command_executed)
local target="let g:command_executed = 42"
vim.fn.histadd("cmd",target)
local q=invoke(target)
assert(q:get_selection().value==target)
a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
assert(vim.wait(1000,function() return q.closed and vim.g.command_executed==42 end,5))
assert(a.nvim_get_current_win()==original and #a.nvim_list_wins()==1)
-- A fresh require must respect the user's replacement mapping.
a.nvim_set_keymap("c",plug,"<Esc>",{noremap=true})
package.loaded["telescope"]=nil
assert(require("telescope").setup)
assert(binding().rhs=="<Esc>" and not binding().callback)
print("PASS: native command-line Plug, literal capture, cancel, Enter selection and reload guard")
