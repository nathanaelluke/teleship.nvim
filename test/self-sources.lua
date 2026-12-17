-- Test-only: native runtime contributes the same self filetypes/module choices
-- as the original without installing Lua ftplugins or spoofing package.path.
local a=vim.api
local t=require("telescope")
t.setup({defaults={initial_mode="normal"}})
require("telescope.config")
require("telescope.finders")
local sources=require("telescope._editor_sources")
-- A module on package.path, the only kind upstream's reloader keeps.
local dir=vim.fn.tempname()
vim.fn.mkdir(dir,"p")
vim.fn.writefile({"return {}"},dir.."/teleship_reload_probe.lua")
package.path=dir.."/?.lua;"..package.path
require("teleship_reload_probe")
package.loaded["_teleship_hidden"]={}
-- builtin.reloader's filter, removal-while-iterating included.
local function upstream()
  local list=vim.tbl_keys(package.loaded)
  local width=0
  for index,name in pairs(list) do
    if type(require(name))~="table" or name:sub(1,1)=="_" or package.searchpath(name,package.path)==nil then
      table.remove(list,index)
    elseif #name>width then width=#name end
  end
  return list,width
end
local want,width=upstream()
local opts={}
local names=sources.packages(opts)
assert(vim.deep_equal(names,want),vim.inspect({names,want}))
assert(opts.column_len==width)
assert(vim.tbl_contains(names,"teleship_reload_probe"))
local state=require("telescope.actions.state")
for _,name in ipairs({"TelescopePrompt","TelescopeResults"}) do
  require("telescope.builtin").filetypes({default_text=name,previewer=false})
  local p=assert(state.get_current_picker(a.nvim_get_current_buf()))
  assert(vim.wait(5000,function()
    local sel=p:get_selection()
    return sel and sel.value==name
  end,10),name)
  p:close()
end
print("PASS: native filetype picker and reloader filter matching builtin.reloader")
