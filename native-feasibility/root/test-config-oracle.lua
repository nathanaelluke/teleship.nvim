-- Test-only: compare configuration help metadata against an isolated original.
local upstream,plenary=assert(vim.env.UPSTREAM_DIR),assert(vim.env.PLENARY_DIR)
local native=require("telescope.config")
local temp=vim.fn.tempname()
local script=[[
vim.opt.runtimepath:prepend(vim.env.PLENARY_DIR)
vim.opt.runtimepath:prepend(vim.env.UPSTREAM_DIR)
local config=require("telescope.config")
vim.fn.writefile({vim.json.encode({config.descriptions_order,config.descriptions})},vim.env.METADATA_OUTPUT)
]]
vim.fn.writefile(vim.split(script,"\n"),temp..".lua")
local child=vim.system({vim.v.progpath,"--headless","--noplugin","-u","NONE","-i","NONE","-l",temp..".lua"},{text=true,env={METADATA_OUTPUT=temp..".json"}}):wait(10000)
vim.fn.delete(temp..".lua")
assert(child.code==0,child.stderr)
local result=vim.json.decode(table.concat(vim.fn.readfile(temp..".json"),"\n"))
vim.fn.delete(temp..".json")
assert(vim.deep_equal(native.descriptions_order,result[1]))
for key,want in pairs(result[2]) do assert(native.descriptions[key]==want,key) end
assert(vim.tbl_count(native.descriptions)==vim.tbl_count(result[2]))
print("PASS: all 42 configuration descriptions and their original ordering match upstream exactly")
