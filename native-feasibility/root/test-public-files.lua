-- Assertion-only fixture for the generic native picker integration.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local b=require("telescope.builtin")
local actions=require("telescope.actions")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"first","🙂 middle","last"},root.."/Alpha note.txt")
vim.fn.writefile({"second"},root.."/Beta.txt")
local find=b._public_find_files or b.find_files
local event
local picker,err=open_active(find,{cwd=root,default_text="Alpha",previewer=false,initial_mode="normal",
  on_complete={function(p)event=p end},
})
assert(picker,err)
assert(vim.wait(6000,function()return picker:get_selection()~=nil and event~=nil end,5))
assert(event==picker and picker.manager:num_results()>0)
local entry=picker:get_selection()
assert(entry.filename=="Alpha note.txt" and entry.path==root.."/Alpha note.txt",vim.inspect(entry))
assert(require("telescope.actions.state").get_selected_entry()==entry)
actions.select_default(picker.prompt_bufnr)
assert(a.nvim_buf_get_name(0)==root.."/Alpha note.txt")
vim.fn.delete(root,"rf")
print("PASS: generic native find_files, callbacks, manager/entry identity and accept")
