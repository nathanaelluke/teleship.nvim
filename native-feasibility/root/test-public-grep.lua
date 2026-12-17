-- Assertion fixture using the canonical native picker, manager and finder.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local b=require("telescope.builtin")
local actions=require("telescope.actions")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"🙂 token","other"},root.."/a.txt")
vim.fn.writefile({"prefix second","needle.* literal","needleXX regex"},root.."/b.txt")
local function selected(p,file,line,col)
  local e
  assert(vim.wait(8000,function()
    e=p:get_selection()
    return e and e.filename==file and e.lnum==line and e.col==col
  end,5),vim.inspect(e))
  return e
end
local live=b._public_live_grep or b.live_grep
local p,err=open_active(live,{cwd=root,default_text="token",initial_mode="normal",previewer=false})
assert(p,err)
local e=selected(p,"a.txt",1,6)
assert(e.text=="🙂 token" and e.path==root.."/a.txt" and p.finder)
local event
p:register_completion_callback(function(picker)event=picker end)
p:set_prompt("second")
e=selected(p,"b.txt",1,8)
assert(event==p and require("telescope.actions.state").get_selected_entry()==e)
actions.select_default(p.prompt_bufnr)
assert(a.nvim_buf_get_name(0)==root.."/b.txt")
local fixed=b._public_grep_string or b.grep_string
p,err=open_active(fixed,{cwd=root,search="needle.*",initial_mode="normal",previewer=false})
assert(p,err)
e=selected(p,"b.txt",2,1)
assert(e.text=="needle.* literal")
p:close()
vim.fn.delete(root,"rf")
print("PASS: canonical native grep uses common picker lifecycle, cached finder, entry identity and accept")
