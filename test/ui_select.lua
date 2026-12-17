-- Real externally supplied ui-select and Plenary, unmodified. No legacy
-- Telescope Lua source on the runtime path, and no replacement callbacks.
local a = vim.api
vim.opt.rtp:append(assert(vim.env.PLENARY_DIR))
vim.opt.rtp:append(assert(vim.env.TELESCOPE_UI_ROOT))
local telescope = require "telescope"
local state = require "telescope.actions.state"
assert(debug.getinfo(require("telescope.pickers").new, "S").what == "C")
assert(debug.getinfo(require("telescope.actions.mt").transform_mod,"S").what == "C")
telescope.setup({extensions={["ui-select"]={require("telescope.themes").get_dropdown({initial_mode="normal"})}}})
telescope.load_extension("ui-select")
local origin = a.nvim_get_current_win()
local log = {}
local function submit(prompt, key)
  for _, m in ipairs(a.nvim_buf_get_keymap(prompt, "n")) do
    if m.lhs == key then return m.callback() end
  end
  error("missing default key: " .. key)
end
local source = {{name="alpha"}, {name="beta"}}
vim.ui.select(source, {prompt="Pick:", format_item=function(x) return x.name end}, function(value,index)
  assert(a.nvim_get_current_win() == origin, "extension callback ran in wrong window")
  log[#log+1] = {value,index}
end)
local prompt = a.nvim_get_current_buf()
local p = assert(state.get_current_picker(prompt))
assert(vim.wait(3000,function() return p:get_selection() ~= nil end, 5))
assert(p.prompt_title=="Pick")
submit(prompt,"<CR>")
assert(vim.wait(3000,function() return #log==1 end,5))
assert(log[1][1]==source[1] and log[1][2]==1,vim.inspect(log))
vim.ui.select({"cancel me"},{},function(value,index) log[#log+1]={value,index} end)
prompt = a.nvim_get_current_buf()
p = assert(state.get_current_picker(prompt))
assert(vim.wait(3000,function() return p:get_selection() ~= nil end, 5))
submit(prompt,"<Esc>")
assert(vim.wait(3000,function() return #log==2 end,5))
assert(log[2][1]==nil and log[2][2]==nil and #a.nvim_list_wins()==1)
print("PASS: unchanged telescope-ui-select selects and cancels on native public picker")
