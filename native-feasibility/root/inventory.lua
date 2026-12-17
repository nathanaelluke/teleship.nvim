-- Test-only audit. Reads names from pinned upstream source, not its runtime.
local upstream=assert(vim.env.UPSTREAM_DIR)
local builtin=require("telescope.builtin")
local source=table.concat(vim.fn.readfile(upstream.."/lua/telescope/builtin/init.lua"),"\n")
local names,missing={},{}
for name in source:gmatch("\nbuiltin%.([%w_]+)%s*=") do
  names[#names+1]=name
  if type(builtin[name])~="function" then missing[#missing+1]=name end
end
print(("%d/%d public builtin names have native functions"):format(#names-#missing,#names))
if #missing>0 then print("Missing builtins: "..table.concat(missing,", ")) end
local unavailable={}
local reference=vim.fn.glob(upstream.."/lua/telescope/**/*.lua",false,true)
for _,f in ipairs(reference) do
  local name=f:sub(#upstream+#"/lua/"+1):gsub("%.lua$",""):gsub("/init$",""):gsub("/",".")
  local ok,result=pcall(require,name)
  if not ok or result==nil then unavailable[#unavailable+1]=name end
end
print(("%d/%d pinned runtime module names load"):format(#reference-#unavailable,#reference))
if #unavailable>0 then print("Unavailable modules: "..table.concat(unavailable,", ")) end
if vim.env.REQUIRE_NATIVE_INVENTORY=="1" then
  assert(#missing==0 and #unavailable==0,"native inventory is incomplete")
end
