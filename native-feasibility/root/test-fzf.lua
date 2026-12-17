-- External unchanged fzf-native integration; dependency never ships with the port.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"alpha"},root.."/Alpha.txt")
vim.fn.writefile({"beta"},root.."/beta.txt")
vim.fn.writefile({"other"},root.."/other.txt")
local t=require("telescope")
t.setup({extensions={fzf={case_mode="ignore_case",fuzzy=true}}})
local config=require("telescope.config").values
local base=config.file_sorter
local fzf=t.load_extension("fzf")
assert(type(fzf.native_fzf_sorter)=="function" and config.file_sorter~=base)
local p=open_active(require("telescope.builtin").find_files,{cwd=root,default_text="alp !beta",previewer=false,initial_mode="normal"})
assert(vim.wait(5000,function()return p:get_selection()~=nil end,5))
assert(p:get_selection().filename=="Alpha.txt" and p.manager:num_results()==1)
require("telescope.actions").select_default(p.prompt_bufnr)
assert(a.nvim_buf_get_name(0)==root.."/Alpha.txt")
vim.fn.delete(root,"rf")
print("PASS: unchanged fzf-native overrides stock selection in all-Ship Telescope runtime")
