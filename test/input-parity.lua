-- Compare each picker with the input order in this Neovim process. LuaJIT
-- table traversal order can change between two runs of the same plugin.
local api = vim.api
local actions = require("telescope.actions")
local builtin = require("telescope.builtin")
local open = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/helper.lua")
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.o.columns, vim.o.lines = 160, 50

local function selected(p)
  assert(
    vim.wait(4000, function()
      return p:get_selection() ~= nil
    end, 10),
    "empty picker"
  )
  return p:get_selection().ordinal
end

-- The returned tables belong to Neovim. Observe them before the picker
-- consumes them, including buffer-local commands and the non-command key.
api.nvim_create_user_command("TestGlobal", function() end, {})
api.nvim_buf_create_user_command(0, "TestLocal", function() end, {})
local names, originals = {}, {}
for _, key in ipairs({ "nvim_get_commands", "nvim_buf_get_commands" }) do
  local fn = api[key]
  originals[key] = fn
  api[key] = function(...)
    local result = fn(...)
    for name, command in pairs(result) do
      if name ~= true then
        table.insert(names, command.name)
      end
    end
    return result
  end
end
local p = open(builtin.commands, { initial_mode = "normal" })
for key, fn in pairs(originals) do
  api[key] = fn
end
assert(vim.tbl_contains(names, "TestGlobal") and vim.tbl_contains(names, "TestLocal"))
assert(selected(p) == names[1])
local got = {}
for entry in p.manager:iter() do
  table.insert(got, entry.ordinal)
end
assert(vim.deep_equal(got, names), vim.inspect({ got, names }))
actions.close(p.prompt_bufnr)

-- Real modules, including a similarly named module outside the prefix.
local prefix = "teleship_fixture"
local keys = { prefix, prefix .. ".child", "other." .. prefix }
package.path = root .. "/?.lua;" .. package.path
for _, name in ipairs(keys) do
  local path = root .. "/" .. name:gsub("%.", "/") .. ".lua"
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile({ "return {}" }, path)
  require(name)
end
local original_keys = vim.tbl_keys
vim.tbl_keys = function(t)
  if t == package.loaded then
    return vim.deepcopy(keys)
  end
  return original_keys(t)
end
p = open(builtin.reloader, { initial_mode = "normal" })
vim.tbl_keys = original_keys
assert(selected(p) == prefix)
actions.select_default(p.prompt_bufnr)
assert(not package.loaded[prefix] and not package.loaded[prefix .. ".child"])
assert(package.loaded["other." .. prefix], "reloader removed an unrelated module")

-- Cover multiple batches of directory entries, including a symlink.
local dir = root .. "/listing"
vim.fn.mkdir(dir .. "/nested", "p")
for i = 1, 140 do
  vim.fn.writefile({ tostring(i) }, dir .. "/entry " .. i)
end
assert(vim.uv.fs_symlink(dir, root .. "/linked"))
for _, path in ipairs({ dir, root .. "/linked" }) do
  local expected
  require("plenary.scandir").ls_async(path, {
    hidden = true,
    group_directories_first = true,
    on_exit = function(lines)
      expected = lines
    end,
  })
  assert(vim.wait(4000, function()
    return expected ~= nil
  end, 10))
  assert(#expected == 141)
  p = open(builtin.find_files, { initial_mode = "normal", find_command = { "printf", "%s\\n", path } })
  local lines
  assert(vim.wait(4000, function()
    lines = api.nvim_buf_get_lines(api.nvim_win_get_buf(p.preview_win), 0, -1, false)
    return #lines == #expected
  end, 10))
  for i, line in ipairs(expected) do
    assert(lines[i] == line, vim.inspect({ path, i, line, lines[i] }))
  end
  actions.close(p.prompt_bufnr)
end
vim.fn.delete(root, "rf")
print("PASS: command order, module reload scope and complete directory previews")
