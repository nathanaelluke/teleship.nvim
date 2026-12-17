-- Test-only: native runtime contributes the same self filetypes/module choices
-- as the original without installing Lua ftplugins or spoofing package.path.
local a=vim.api
local t=require("telescope")
t.setup({defaults={initial_mode="normal"}})
require("telescope.config")
require("telescope.finders")
package.loaded["telescope.__unbacked_module_audit"]={}
local sources=require("telescope._editor_sources")
local names=sources.packages()
assert(vim.tbl_contains(names,"telescope"))
assert(vim.tbl_contains(names,"telescope.config"))
assert(vim.tbl_contains(names,"telescope.finders"))
assert(not vim.tbl_contains(names,"telescope.__unbacked_module_audit"))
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
print("PASS: native filetype and reloader pickers list their own binary runtime's filetypes and modules")
