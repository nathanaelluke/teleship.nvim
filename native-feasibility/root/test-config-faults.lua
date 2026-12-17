-- Test-only, exercising clean errors at the native LuaJIT API boundary.
local c=require("telescope.config").values
local name="telescope.previewers"
local saved=package.loaded[name]
local marker={}
local function no_crash()
  local ok,err=pcall(c.qflist_previewer,{})
  assert(not ok and type(err)=="string" and err:find("vim_buffer_qflist",1,true))
end
package.loaded[name]={}
for i=1,30 do no_crash() end
vim.fn.setqflist({{bufnr=vim.api.nvim_get_current_buf(),lnum=1,col=1,text="fault"}})
local b=require("telescope.builtin")
local before=vim.api.nvim_get_current_win()
for i=1,10 do
  local normal,message=pcall(b.quickfix,{})
  assert(not normal and type(message)=="string" and message:find("vim_buffer_qflist",1,true), tostring(message))
  assert(vim.api.nvim_get_current_win()==before)
end
package.loaded[name]=setmetatable({},{__index=function()error(marker)end})
local ok,err=pcall(c.file_previewer)
assert(not ok and rawequal(err,marker))
package.loaded[name]={ vim_buffer_vimgrep={new=function(first,second)
  assert(first==42 and second==43)
  return "alpha", nil, "omega"
end}}
local returned={n=select("#",c.grep_previewer(42,43)),c.grep_previewer(42,43)}
assert(returned.n==3 and returned[1]=="alpha" and returned[3]=="omega")
package.loaded[name]=saved
assert(type(c.file_previewer({}))=="table")
print("PASS: missing configured factories raise safely, callbacks keep error identity and multiple values")
