-- Test fixture, not shipped with the pure Ship runtime.
local a=vim.api
local native=require("ship_native_files")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"first content"},root.."/Alpha.txt")
vim.fn.writefile({"second content"},root.."/Alpha note.txt")
local original=a.nvim_get_current_win()
local session,err=native.find_files(root,"Alpha")
assert(session,err)
assert(a.nvim_win_is_valid(session.win) and a.nvim_win_get_config(session.win).relative=="editor")
assert(a.nvim_get_current_win()==session.prompt_win)
assert(vim.deep_equal(a.nvim_buf_get_lines(session.buf,0,-1,false),{"Alpha.txt","Alpha note.txt"}))
local select,close
for _,map in ipairs(a.nvim_buf_get_keymap(session.prompt,"n")) do
  if map.lhs=="<CR>" then select=map.callback end
  if map.lhs=="q" then close=map.callback end
end
assert(type(select)=="function" and debug.getinfo(select,"S").what=="C")
assert(type(close)=="function" and debug.getinfo(close,"S").what=="C")
a.nvim_feedkeys(vim.keycode("<C-n><CR>"),"x",false)
assert(not a.nvim_win_is_valid(session.win),"selection did not close the picker")
assert(a.nvim_get_current_win()==original)
assert(a.nvim_buf_get_name(0)==root.."/Alpha note.txt",a.nvim_buf_get_name(0))
assert(a.nvim_get_current_line()=="second content")
session=native.find_files(root,"Alpha")
a.nvim_buf_set_lines(session.prompt,0,-1,false,{"note"})
a.nvim_exec_autocmds("TextChanged",{buffer=session.prompt})
assert(vim.deep_equal(a.nvim_buf_get_lines(session.buf,0,-1,false),{"Alpha note.txt"}))
a.nvim_feedkeys("q","x",false)
assert(not a.nvim_win_is_valid(session.win) and not a.nvim_win_is_valid(session.prompt_win),"q did not close both windows")
assert(a.nvim_buf_get_name(0)==root.."/Alpha note.txt","cancel changed the user's selected file")
vim.fn.delete(root,"rf")
print("PASS: real Neovim window, native Ship mappings, keyboard file selection and cancellation")
