local t=require("telescope")
local got={}
for _,label in ipairs({"start","ok","warn","info","error"}) do
  vim.health[label]=function(s)got[#got+1]={label,s} end
end
package.preload["telescope._extensions.zeta"]=function()
  return t.register_extension({exports={},health=function()vim.health.ok("zeta checked")end})
end
package.preload["telescope._extensions.alpha"]=function()
  return t.register_extension({exports={}})
end
t.setup({})
t.load_extension("zeta")
t.load_extension("alpha")
local ret,err=require("telescope.health").check()
assert(not err,err)
local expected={"===== Installed extensions =====","Telescope Extension: `alpha`","No healthcheck provided","Telescope Extension: `zeta`","zeta checked"}
for i,s in ipairs(expected) do assert(got[#got-#expected+i][2]==s,vim.inspect(got)) end
print("PASS: native health reports dependencies and runs unchanged extension health callbacks in order")
