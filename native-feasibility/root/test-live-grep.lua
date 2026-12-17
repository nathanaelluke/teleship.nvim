-- Pure runtime exercised here through the real native finder and ripgrep.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"🙂 token","other"},root.."/first.txt")
vim.fn.writefile({"prefix second","ignore"},root.."/second.txt")
vim.fn.writefile({"second hidden"},root.."/.hidden")
local b=require("telescope.builtin")
assert(debug.getinfo(b.live_grep,"S").what=="C")
local session,err=open_active(b.live_grep,{cwd=root,default_text="token",previewer=false,initial_mode="normal"})
assert(session,err)
local function expect(text)
  assert(vim.wait(8000,function()
    local rows=vim.tbl_filter(function(line)return line~="" end,a.nvim_buf_get_lines(session.results_bufnr,0,-1,false))
    return #rows==1 and rows[1]:find(text,1,true)~=nil
  end,5),vim.inspect(vim.tbl_filter(function(line)return line~="" end,a.nvim_buf_get_lines(session.results_bufnr,0,-1,false))))
end
expect("first.txt:1:6:🙂 token")
for _,word in ipairs({"prefix","token","prefix","second"}) do
  session:set_prompt(word)
end
expect("second.txt:1:8:prefix second")
a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
assert(a.nvim_buf_get_name(0)==root.."/second.txt",a.nvim_buf_get_name(0))
assert(a.nvim_win_get_cursor(0)[1]==1)
session=open_active(b.live_grep,{cwd=root,default_text="token",previewer=false,initial_mode="normal"})
expect("first.txt:1:6:🙂 token")
a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
assert(a.nvim_buf_get_name(0)==root.."/first.txt")
assert(a.nvim_win_get_cursor(0)[1]==1)
vim.fn.delete(root,"rf")
print("PASS: pure Ship live grep, real ripgrep, cancellation, hidden paths and UTF-8 byte offsets")
