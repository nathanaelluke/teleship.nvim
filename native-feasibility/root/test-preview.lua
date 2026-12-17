-- Test fixture only; the runtime being tested contains no Lua source.
local a=vim.api
vim.o.columns=140
vim.o.lines=40
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"first body","first final"},root.."/Alpha.txt")
vim.fn.writefile({"second body","second final"},root.."/Alpha note.txt")
local native=require("ship_native_files")
local session=native.find_files(root,"Alpha")
assert(session and a.nvim_win_is_valid(session.preview_win),"file preview window did not mount")
local function expecting(line)
  assert(vim.wait(6000,function()
    return a.nvim_buf_get_lines(session.preview,0,1,false)[1]==line
  end,5),vim.inspect(a.nvim_buf_get_lines(session.preview,0,-1,false)))
end
expecting("first body")
a.nvim_feedkeys(vim.keycode("<C-n>"),"x",false)
expecting("second body")
a.nvim_buf_set_lines(session.prompt,0,-1,false,{"Alpha.txt"})
a.nvim_exec_autocmds("TextChanged",{buffer=session.prompt})
expecting("first body")
vim.v.errmsg=""
a.nvim_buf_set_lines(session.prompt,0,-1,false,{"note"})
a.nvim_exec_autocmds("TextChanged",{buffer=session.prompt})
a.nvim_feedkeys("q","x",false)
assert(not a.nvim_win_is_valid(session.preview_win),"preview remained open after cancel")
vim.wait(100,function()return false end,10)
assert(vim.v.errmsg=="",vim.v.errmsg)
vim.fn.delete(root,"rf")
print("PASS: pure Ship picker asynchronously previews active files and cancels pending previews on close")
