-- One fresh Neovim per sample. The driver gives each runtime the same files.
local api, uv = vim.api, vim.uv
local native = vim.env.BENCH_KIND == "teleship"
local files = tonumber(vim.env.BENCH_FILES)
vim.o.columns, vim.o.lines = 160, 48
if not native then vim.opt.rtp:prepend(vim.env.PLENARY_DIR) end
vim.opt.rtp:prepend(vim.env.BENCH_RUNTIME)
local result = {}
local function ms(start) return (uv.hrtime() - start) / 1e6 end
local start = uv.hrtime()
vim.cmd.runtime(native and "plugin/telescope.vim" or "plugin/telescope.lua")
local telescope = require("telescope")
telescope.setup({})
result.setup_ms = ms(start)
assert((debug.getinfo(telescope.setup, "S").what == "C") == native)
local builtin = require("telescope.builtin")
local state = require("telescope.actions.state")
local actions = require("telescope.actions")
local function measure(name, opts, expected, query)
  local complete = false
  opts.on_complete = {function() complete = true end}
  opts.initial_mode, opts.previewer = "normal", false
  local started = uv.hrtime()
  builtin[name](opts)
  local p = assert(state.get_current_picker(api.nvim_get_current_buf()))
  local function wait_for(count)
    assert(vim.wait(60000, function()
      return complete and p.manager:num_results() == count and p:get_selection() ~= nil
    end, 1), ("%s expected %d matches, got %d"):format(name, count, p.manager:num_results()))
  end
  assert(vim.wait(60000, function() return p:get_selection() ~= nil end, 1), name)
  result[name.."_first_ms"] = ms(started)
  wait_for(expected)
  result[name.."_all_ms"] = ms(started)
  if query then
    result.files_rss_mib = uv.resident_set_memory() / 2^20
    -- Time the next character after a settled search, including the rescore.
    complete = false
    p:set_prompt("z")
    wait_for(files / 10)
    complete = false
    started = uv.hrtime()
    p:set_prompt("zx")
    wait_for(files / 100)
    result.refine_ms = ms(started)
  end
  actions.close(p.prompt_bufnr)
end
measure("find_files", {find_command={"rg","--files"}}, files, true)
measure("live_grep", {default_text="needle"}, files / 100)
assert(vim.v.errmsg=="", vim.v.errmsg)
vim.fn.writefile({vim.json.encode(result)}, vim.env.BENCH_OUT)
