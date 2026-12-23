-- Test driver only. This file is not part of the native runtime package.
local api=vim.api
local m=require("ship_native_files")
assert(debug.getinfo(m.search,"S").what=="C","the search export was not native")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
local function write(name)
  local stream=assert(io.open(root.."/"..name,"wb"))
  stream:write("fixture\n")
  stream:close()
end
write("Alpha.txt")
write("Alpha note.txt")
write("Beta.txt")
write(".secret")
-- APFS rejects invalid UTF-8 and sgrep cannot print it. The newline works everywhere.
local raw=(vim.fn.has("mac")==1 or vim.fn.executable("sgrep")==1) and "ship-⛵\n.txt" or "invalid-"..string.char(0xff).."\n.txt"
write(raw)
local results,err=m.search(root,"Alpha")
assert(results,err)
assert(results[1]=="Alpha.txt" and results[2]=="Alpha note.txt",vim.inspect(results))
results=assert(m.search(root,"",true))
assert(vim.tbl_contains(results,raw),"the native module lost the newline-containing filename")
assert(vim.tbl_contains(results,".secret"),"the native module ignored hidden files")
local bad,msg=m.search({},false)
assert(bad==nil and type(msg)=="string","native argument validation did not return an error")
vim.fn.delete(root,"rf")
print("PASS: stock Neovim called pure Ship search, exact ranking, hidden files, and filename bytes")
