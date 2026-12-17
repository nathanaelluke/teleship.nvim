-- Test-only. Telescope's public builtins leave the picker in action state,
-- rather than returning the internal picker object.
local state=require("telescope.actions.state")
return function(builtin,opts)
  builtin(opts)
  local picker=state.get_current_picker(vim.api.nvim_get_current_buf())
  return assert(picker,"expected Telescope builtin to open a picker")
end
