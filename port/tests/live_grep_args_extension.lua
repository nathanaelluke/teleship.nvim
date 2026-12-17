-- Run unmodified telescope-live-grep-args against real ripgrep, not a
-- command-generator mock or a prerecorded set of matches.
local api = vim.api
assert(vim.fn.executable("rg") == 1, "live-grep-args test needs ripgrep")
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/nested path", "p")
local target = root .. "/nested path/code μ.lua"
vim.fn.writefile({ "header", "prefix target text suffix", "last" }, target)
vim.fn.writefile({ "target text", "mixed CASE" }, root .. "/other.txt")
vim.fn.writefile({ "target text" }, root .. "/.hidden.txt")
local noise = {}
for i = 1, 20000 do noise[i] = "stale query " .. i end
vim.fn.writefile(noise, root .. "/stream.txt")
local telescope = require "telescope"
local state = require "telescope.actions.state"
local actions = require "telescope.actions"
local quote = require("telescope-live-grep-args.actions").quote_prompt({ postfix = " -g '*.lua'" })
local function exercise()
  telescope.setup({
    defaults = { history = false, cache_picker = false },
    extensions = { live_grep_args = { auto_quoting = true, mappings = { n = { ["Q"] = quote } } } },
  })
  local grep = telescope.load_extension("live_grep_args")
  local called = 0
  grep.live_grep_args({
    cwd = root, initial_mode = "normal", sorting_strategy = "ascending", previewer = false,
    theme = "dropdown", disable_devicons = true,
    additional_args = function(opts)
      assert(opts.cwd == root)
      called = called + 1
      return { "--no-config", "--threads=1" }
    end,
  })
  local p = assert(state.get_current_picker(api.nvim_get_current_buf()), "no grep picker")
  local prompt = p.prompt_bufnr
  local function wait_for(label, pred)
    assert(vim.wait(3500, function() return p.error or pred() end, 3), label .. " timeout")
    assert(not p.error, p.error)
  end
  local function ready(query, count)
    wait_for(query, function()
      return state.get_current_line() == query and p.manager and p.manager:num_results() == count
        and (count == 0 or p:get_selection() and p:get_selection() == p.manager:get_entry(1))
    end)
  end
  ready("", 0)
  p:set_prompt("stale query")
  wait_for("stream", function()
    return state.get_current_line() == "stale query" and p.manager and p.manager:num_results() > 1
  end)
  assert(p.manager:num_results() < #noise, "replacement did not interrupt stream")
  p:set_prompt("target text")
  ready("target text", 2)
  local names = {}
  for entry in p.manager:iter() do names[vim.fs.basename(entry.filename)] = true end
  assert(names["other.txt"] and names["code μ.lua"] and not names[".hidden.txt"], "autoquote or hidden files")
  local mapped
  for _, binding in ipairs(api.nvim_buf_get_keymap(prompt, "n")) do
    if binding.lhs == "Q" then mapped = binding.callback end
  end
  assert(mapped, "extension's quote mapping not installed")
  mapped()
  ready([["target text" -g '*.lua']], 1)
  local entry = p:get_selection()
  assert(entry.path == target and entry.lnum == 2 and entry.col == 8, "vimgrep path or coordinates: " .. vim.inspect(entry))
  assert(entry.text == "prefix target text suffix", "vimgrep text")
  p:set_prompt([["target text" --hidden -g '*.txt']])
  ready([["target text" --hidden -g '*.txt']], 2)
  p:set_prompt("")
  ready("", 0)
  p:set_prompt([["mixed case" -i -g '*.txt']])
  ready([["mixed case" -i -g '*.txt']], 1)
  assert(p:get_selection().path == root .. "/other.txt", "flagged search")
  p:set_prompt([["target text" -g '*.lua']])
  ready([["target text" -g '*.lua']], 1)
  actions.select_default(prompt)
  wait_for("open result", function()
    return api.nvim_buf_get_name(0) == target and not api.nvim_buf_is_valid(prompt)
  end)
  assert(api.nvim_win_get_cursor(0)[1] == 2, "wrong target line")
  assert(called == 1, "additional arguments callback count")
end
local ok, err = xpcall(exercise, debug.traceback)
vim.fn.delete(root, "rf")
assert(ok, err)
print("PASS: unmodified live-grep-args interrupts real rg, applies quoting/globs/flags, preserves coordinates and opens result")
