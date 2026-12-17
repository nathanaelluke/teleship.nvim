-- Exercise native mappings and highlight APIs against the same Neovim
-- instance and callback tables as the pinned reference implementation.
local api=vim.api
local root,reference='native',assert(vim.env.UPSTREAM_DIR)
local function load(dir,name)
  if dir=='native' then
    local key = 'telescope.'..name:gsub('/','.')
    package.loaded[key]=nil
    return require(key)
  end
  local source=assert(loadfile(dir..'/lua/telescope/'..name..'.lua'))
  setfenv(source, setmetatable({require=function(mod)
    if mod=='telescope.log' then return assert(loadfile(dir..'/lua/telescope/log.lua'))() end
    return require(mod)
  end}, {__index=_G}))
  return source()
end
local expected = load(reference, "mappings")
local actual = load(root, "mappings")
local actions = require("telescope.actions")
local config = require("telescope.config")
assert(debug.getinfo(actual.apply_keymap,'S').what=='C')
local Checks = 0
local function eq(a, b, label)
  if not vim.deep_equal(a, b) then
    error(label .. "\nexpected " .. vim.inspect(a) .. "\ngot " .. vim.inspect(b), 2)
  end
  Checks = Checks + 1
end

local function signature(binding)
  if type(binding) ~= "table" then return binding end
  local ret = { type = binding.type, opts = binding.opts }
  for i, v in ipairs(binding) do ret[i] = signature(v) end
  return ret
end

local ndefault = 0
for _, mode in ipairs({ "i", "n" }) do
  eq(vim.tbl_count(expected.default_mappings[mode]), vim.tbl_count(actual.default_mappings[mode]), "map count")
  for key, binding in pairs(expected.default_mappings[mode]) do
    eq(signature(binding), signature(actual.default_mappings[mode][key]), "default " .. mode .. " " .. key)
    ndefault = ndefault + 1
  end
end

local function snapshot(buf)
  local maps = {}
  for _, mode in ipairs({ "i", "n" }) do
    for _, item in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
      -- File position, generated IDs and buffer number differ by construction.
      item.sid, item.lnum, item.buffer = nil, nil, nil
      item.callback = item.callback and true or false
      if item.desc and item.desc:match("^telescopej|") then item.desc = vim.json.decode(item.desc:sub(12)) end
      maps[mode .. ":" .. item.lhs] = item
    end
  end
  return maps
end

local events, active = 0, nil
local id = api.nvim_create_autocmd("User", { pattern = "TelescopeKeymap", callback = function() events = events + 1 end })
local function callback(buf)
  assert(buf == active, "callback did not receive the prompt buffer")
  return "reply"
end
local function run(module, how)
  local buf = api.nvim_create_buf(false, true)
  active, events = buf, 0
  local opts = { silent = false, desc = "選択 | test", nowait = true, expr = true }
  local configured = {
    I = {
      ["<Tab>"] = false, ["<C-n>"] = "close",
      ["jk"] = { "<esc>", type = "command", opts = { nowait = true, desc = "insert escape" } },
      ["jx"] = { "select_vertical", type = "action_key" },
      ["jw"] = { callback, type = "action", opts = { desc = "local action" } },
      ["jz"] = { actions.toggle_selection + actions.move_selection_next, type = "action" },
    },
    n = {
      ["m"] = false, ["k"] = "close", ["y"] = callback,
      ["<esc>"] = "move_to_top", ["z"] = { "x", type = "command" },
    },
  }
  local function attach(prompt, map)
    assert(prompt == buf)
    map({ "n", "I" }, "xx", callback, opts)
    map("N", "<ESC>", false)
    map("i", "<c-n>", callback)
    map("n", "k", "move_to_bottom")
    map("n", "xv", callback)
    map("n", "xv", { "v", type = "command" }, { noremap = false, silent = false })
    assert(snapshot(buf)["n:xx"], "attached map not visible before callback returned")
    if how == "nil" then return end
    return how ~= "only"
  end
  local success, err = pcall(module.apply_keymap, buf, how ~= "stock" and attach or nil,
    how ~= "stock" and configured or nil)
  local result = { maps = snapshot(buf), opts = opts, nested = configured.I.jw.opts, success = success }
  if not success then
    result.err = err:match("Attach mappings must always return.*") or err
  end
  if how == "all" or how == "only" then
    for _, item in ipairs(api.nvim_buf_get_keymap(buf, "n")) do
      if item.lhs == "xx" then result.return_value = item.callback() end
    end
    result.events = events
    assert(result.return_value == "reply" and result.events == 1)
  end
  api.nvim_buf_delete(buf, { force = true })
  return result
end
for _, how in ipairs({ "stock", "all", "only", "nil" }) do
  local a, b = run(expected, how), run(actual, how)
  eq(a.success, b.success, how .. " success")
  eq(a.err, b.err, how .. " error")
  eq(a.opts, b.opts, how .. " explicit opts")
  eq(a.nested, b.nested, how .. " copied opts")
  eq(vim.tbl_count(a.maps), vim.tbl_count(b.maps), how .. " count")
  for lhs, record in pairs(a.maps) do eq(record, b.maps[lhs], how .. " " .. lhs) end
end
api.nvim_del_autocmd(id)

-- Configured default mappings replace rather than supplement stock maps.
local saved = config.values.default_mappings
config.values.default_mappings = { n = { ["x"] = "close", ["y"] = false } }
local a, b = load(reference, "mappings"), load(root, "mappings")
eq(run(a, "stock"), run(b, "stock"), "custom default mappings")
config.values.default_mappings = saved

local old_hl, new_hl = load(reference, "pickers/highlights"), load(root, "pickers/highlights")
assert(debug.getinfo(new_hl.new,'S').what=='C')
local ids = api.nvim_get_namespaces()
local function marks(buf, ns)
  local out = {}
  for _, record in ipairs(api.nvim_buf_get_extmarks(buf, ids[ns], 0, -1, { details = true })) do
    out[#out + 1] = { record[2], record[3], record[4] }
  end
  return out
end
local function highlight(module, eol, icon)
  config.values.hl_result_eol = eol
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, { "● abcdef", "  abc●def", "  third", " +four" })
  local traces = {}
  local picker = {
    results_bufnr = buf, selection_caret = "> ", entry_prefix = "  ", multi_icon = icon,
    highlight_one_row = function(_, seen, ...)
      assert(seen == buf)
      traces[#traces + 1] = { ... }
    end,
  }
  local h = module.new(picker)
  h:hi_display(0, "● ", { { { 0, 2 }, "Comment" }, { { 3, 6 }, "String" } })
  h:hi_display(1, "  ", { { { 0, 3 }, "Number" } })
  h:hi_display(2, "", nil)
  h:hi_display(1, "", {})
  traces[#traces + 1] = marks(buf, "telescope_entry")
  h:hi_display(0, "● ", { { { 1, 5 }, "Function" } })
  traces[#traces + 1] = marks(buf, "telescope_entry")
  h:clear_display()
  traces[#traces + 1] = marks(buf, "telescope_entry")
  h:hi_selection(0, "● ")
  traces[#traces + 1] = marks(buf, "telescope_selection")
  h:hi_selection(1, nil)
  traces[#traces + 1] = marks(buf, "telescope_selection")
  for row = 0, 3 do h:hi_multiselect(row, true) end
  traces[#traces + 1] = marks(buf, "telescope_multiselection")
  h:hi_multiselect(0, false)
  h:hi_multiselect(3, false)
  traces[#traces + 1] = marks(buf, "telescope_multiselection")
  h:hi_sorter(0, "a", "ignored")
  picker.sorter = { highlighter = true }
  h:hi_sorter(1, "prompt", "✓")
  api.nvim_buf_delete(buf, { force = true })
  h:clear_display()
  return traces
end
local eol = config.values.hl_result_eol
for _, mode in ipairs({ true, false }) do
  for _, icon in ipairs({ "●", "+", ".", false }) do
    eq(highlight(old_hl, mode, icon), highlight(new_hl, mode, icon), "extmarks " .. tostring(icon))
  end
end
config.values.hl_result_eol = eol

print('PASS '..Checks..' keymap and extmark comparisons, '..ndefault..' stock mappings')
