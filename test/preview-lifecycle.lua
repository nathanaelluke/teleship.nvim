local api = vim.api
local builtin = require("telescope.builtin")
local actions = require("telescope.actions")
local layout = require("telescope.actions.layout")
local state = require("telescope.actions.state")
local function open(fn, opts)
  opts.initial_mode = "normal"
  fn(opts)
  local p = assert(state.get_current_picker(api.nvim_get_current_buf()))
  assert(vim.wait(3000, function()
    return p:get_selection() ~= nil
  end, 10))
  return p
end
vim.o.columns, vim.o.lines = 160, 50
local function preview(p)
  if not p.preview_win or not api.nvim_win_is_valid(p.preview_win) then
    return {}
  end
  local buf = api.nvim_win_get_buf(p.preview_win)
  return api.nvim_buf_get_lines(buf, 0, -1, false)
end

local p = open(builtin.builtin, { default_text = "find_files" })
assert(
  vim.wait(3000, function()
    local lines = preview(p)
    for _, line in ipairs(lines) do
      if line:find("builtin.find_files", 1, true) then
        return true
      end
    end
  end, 10),
  "missing builtin documentation"
)
local win = p.preview_win
assert(
  vim.wait(2000, function()
    local line = preview(p)[api.nvim_win_get_cursor(win)[1]] or ""
    return line:find("builtin.find_files", 1, true)
  end, 10),
  "preview did not jump to find_files"
)
local status = require("telescope.state").get_status(p.prompt_bufnr)
layout.toggle_preview(p.prompt_bufnr)
assert(api.nvim_win_is_valid(win) and status.layout.preview.winid == win)
assert(vim.wait(2000, function()
  return not api.nvim_win_is_valid(win) and not status.layout.preview
end, 5))
assert(p.preview_win == win)
layout.toggle_preview(p.prompt_bufnr)
assert(api.nvim_win_is_valid(p.preview_win) and p.preview_win ~= win)
assert(status.layout.preview.winid == p.preview_win and status.preview_win == win)
-- Allow the new pane to mount, then close with a removal still queued.
vim.wait(50)
layout.toggle_preview(p.prompt_bufnr)
actions.close(p.prompt_bufnr)
vim.wait(100)
assert(#api.nvim_list_wins() == 1)
local file = vim.fn.tempname() .. ".lua"
vim.fn.writefile({ "local saved = 1" }, file)
for _, saved in ipairs({ false, true }) do
  if saved then
    vim.cmd.edit({ args = { file }, bang = true })
  end
  api.nvim_buf_set_lines(0, 0, -1, false, { "local unsaved = 2" })
  p = open(builtin.colorscheme, { enable_preview = true, default_text = "desert" })
  local want = saved and "local saved = 1" or "local unsaved = 2"
  assert(
    vim.wait(3000, function()
      return preview(p)[1] == want
    end, 10),
    vim.inspect(preview(p))
  )
  actions.close(p.prompt_bufnr)
  assert(api.nvim_get_current_line() == "local unsaved = 2")
end
vim.fn.delete(file)
print("PASS: builtin documentation, preview lifecycle and colorscheme buffer sources")
