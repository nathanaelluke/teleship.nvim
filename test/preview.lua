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

-- A large file is split a piece at a time. Lines that cross or outgrow a
-- piece, CRLF endings and a missing final newline must survive that.
local big=vim.fn.tempname()
local expected={}
for i=1,30000 do expected[i]=("line %d %s"):format(i,("x"):rep(i%50)) end
expected[9000]=("y"):rep(700000)
expected[20000]=""
expected[30001]="no newline"
local file=assert(io.open(big,"wb"))
for i,line in ipairs(expected) do file:write(line,i==#expected and "" or i%3==0 and "\r\n" or "\n") end
file:close()
local buf=a.nvim_create_buf(false,true)
local shown=false
require("telescope.previewers").buffer_previewer_maker(big,buf,{bufname="",callback=function() shown=true end,
  preview={timeout=false,filesize_limit=false}})
assert(vim.wait(20000,function() return shown end,5),"large preview never finished")
assert(vim.deep_equal(a.nvim_buf_get_lines(buf,0,-1,false),expected),"large preview differs from the file")
vim.fn.delete(big)
print("PASS: large previews keep long lines, CRLF endings and an unterminated last line")
