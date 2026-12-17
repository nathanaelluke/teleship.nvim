local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/picker-test-helper.lua")
local a=vim.api
local b=require("telescope.builtin")
local root=vim.fn.tempname()
vim.fn.mkdir(root.."/target folder","p")
vim.fn.writefile({"token","tokens","other"},root.."/target folder/a.txt")
vim.fn.writefile({"token"},root.."/target folder/b.md")
vim.fn.writefile({"token"},root.."/outside.txt")
local calls=0
local s,err=open_active(b.live_grep,{cwd=root,search_dirs={"target folder"},glob_pattern={"*.txt"},word_match=true,
  default_text="token",previewer=false,initial_mode="normal",additional_args=function(opts)
    calls=calls+1
    assert(opts.cwd==root)
    return {"--fixed-strings"}
  end,
})
assert(s,err)
local function check(fragment)
  assert(vim.wait(5000,function()
    local rows=vim.tbl_filter(function(line)return line~="" end,a.nvim_buf_get_lines(s.results_bufnr,0,-1,false))
    return #rows==1 and rows[1]:find(fragment,1,true)~=nil
  end,5),vim.inspect(vim.tbl_filter(function(line)return line~="" end,a.nvim_buf_get_lines(s.results_bufnr,0,-1,false))))
end
check("target folder/a.txt:1:1:token")
s:set_prompt("other")
check("target folder/a.txt:3:1:other")
assert(calls==1)
s:close()
vim.fn.delete(root,"rf")
print("PASS: native grep options, files with spaces, search scope, word matching and one-shot user argv callback")
