-- Run the same real window/keymap/list operations in two clean Neovim
-- processes. The reference and the port never share package.loaded or an
-- editor instance; repeated buffer/window IDs are not used as evidence.
local api = vim.api
local root = vim.fn.fnamemodify(debug.getinfo(1,"S").source:sub(2), ":p:h:h")
local dir = arg[2]
if not dir then
  dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  for _, name in ipairs({ "alpha file.txt", "beta.txt", "gamma.txt", "delta.txt" }) do
    vim.fn.writefile({ "first line", "second line", "third line", "fourth line" }, dir .. "/" .. name)
  end
  local function collect(kind)
    local proc = vim.system({ vim.v.progpath, "--headless", "-i", "NONE", "-u", "NONE", "-l",
      root .. "/tests/action_parity.lua", kind, dir }, { text = true, timeout = 45000 }):wait()
    assert(proc.code == 0 and proc.signal == 0, kind .. ": " .. proc.stderr .. proc.stdout)
    return vim.json.decode(vim.fn.readfile(dir .. "/" .. kind .. ".json")[1])
  end
  local expected, got = collect("upstream"), collect("standalone")
  local mismatches = {}
  local keys = vim.tbl_keys(expected)
  table.sort(keys)
  for _, key in ipairs(keys) do
    if not vim.deep_equal(expected[key], got[key]) then
      mismatches[#mismatches + 1] = key .. ": " .. vim.inspect({ expected = expected[key], actual = got[key] })
    end
  end
  vim.fn.delete(dir, "rf")
  assert(#mismatches == 0, #mismatches .. " action parity failures:\n" ..
    table.concat(vim.list_slice(mismatches, 1, 5), "\n"))
  assert(#keys == vim.tbl_count(got) and #keys > 35)
  print(("PASS: %d upstream action traces in isolated Neovim windows"):format(#keys))
  return
end

local kind = arg[1]
if kind == "upstream" then
  vim.opt.runtimepath:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(vim.env.UPSTREAM_DIR))
else
  vim.opt.runtimepath:prepend(assert(vim.env.TELESCOPE_NATIVE_RUNTIME))
  if vim.env.PICKER_RUNTIME then vim.opt.runtimepath:prepend(vim.env.PICKER_RUNTIME) end
  assert(debug.getinfo(require("telescope.pickers").new,"S").what=="C")
  assert(not pcall(require, "plenary.async"))
end
if kind == "upstream" then vim.cmd.runtime("plugin/telescope.lua") end
vim.o.columns, vim.o.lines = 130, 45
require("telescope").setup({ defaults = { history = false, previewer = false, initial_mode = "normal" } })
local actions = require("telescope.actions")
local state = require("telescope.actions.state")
local trace = {}
local function entries()
  local rows = {
    { value = "alpha", filename = dir .. "/alpha file.txt", lnum = 3, col = 2, qf_type = "I" },
    { value = { text = "inner beta" }, path = dir .. "/beta.txt", filename = dir .. "/delta.txt", lnum = 2, col = 4 },
    { value = "gamma", text = "explicit gamma", filename = dir .. "/gamma.txt", qf_type = "W" },
    { value = { no_text = true }, filename = dir .. "/delta.txt", lnum = 4, col = 1 },
  }
  for i, row in ipairs(rows) do row.ordinal, row.display, row.id = "row " .. i, "row " .. i, i end
  return rows
end
local function run(opts, rows)
  rows = rows or entries()
  opts = vim.tbl_extend("force", {
    prompt_title = "Action fixture", previewer = false, initial_mode = "normal", prompt_prefix = "",
    sorting_strategy = "ascending", scroll_strategy = "cycle", default_text = "row",
    finder = require("telescope.finders").new_table({ results = rows, entry_maker = function(item) return item end }),
    sorter = require("telescope.sorters").empty(),
  }, opts or {})
  local picker = require("telescope.pickers").new({}, opts)
  local ready = false
  picker:register_completion_callback(function() ready = true end)
  picker:find()
  assert(vim.wait(3000, function() return ready or picker.error end, 2) and not picker.error, picker.error or "timeout")
  return picker, picker.prompt_bufnr
end
local function current(p)
  local value, picks = p:get_selection(), {}
  for _, item in ipairs(p:get_multi_selection()) do picks[#picks + 1] = item.id end
  return { value and value.id or 0, table.concat(picks, ","), state.get_selected_entry() == value }
end
for _, order in ipairs({ "ascending", "descending" }) do
  for _, motion in ipairs({ "cycle", "limit" }) do
    for _, count in ipairs({ 1, 3, 4 }) do
      local result = {}
      local p, buf = run({ sorting_strategy = order, scroll_strategy = motion }, vim.list_slice(entries(), 1, count))
      for _, name in ipairs({ "nop", "add_selection", "move_selection_previous", "toggle_selection", "move_selection_next",
        "move_selection_worse", "add_selection", "move_to_bottom", "move_selection_next", "move_to_middle",
        "move_selection_better", "add_selection", "move_to_top", "select_all", "remove_selection", "toggle_all",
        "move_to_middle", "toggle_all", "drop_all", "move_selection_next", "add_selection" }) do
        actions[name](buf)
        result[#result + 1] = current(p)
      end
      trace[order .. "/" .. motion .. "/" .. count] = result
      actions.close(buf)
    end
  end
end

local events = {}
api.nvim_create_autocmd({ "QuickFixCmdPre", "QuickFixCmdPost" }, {
  callback = function(event) events[#events + 1] = event.event end,
})
for _, target in ipairs({ "qflist", "loclist" }) do
  for _, op in ipairs({ "send", "add" }) do
    for _, source in ipairs({ "all", "selected", "smart" }) do
      for _, marked in ipairs({ false, true }) do
        local name = (source == "smart" and "smart_" or "") .. op ..
          (source == "selected" and "_selected" or "") .. "_to_" .. target
        local init = { title = "Initial list", items = { { filename = dir .. "/beta.txt", lnum = 1, text = "seed" } } }
        if target == "qflist" then vim.fn.setqflist({}, " ", init) else vim.fn.setloclist(0, {}, " ", init) end
        local p, buf = run({ sorting_strategy = "descending" })
        if marked then
          actions.move_to_top(buf)
          actions.toggle_selection(buf)
          actions.move_selection_better(buf)
          actions.toggle_selection(buf)
        end
        events = {}
        actions[name](buf)
        local info = { title = 1, items = 1 }
        local data = target == "qflist" and vim.fn.getqflist(info) or vim.fn.getloclist(0, info)
        local result = { title = data.title, events = events, items = {}, closed = state.get_current_picker(buf) == nil }
        for _, item in ipairs(data.items) do
          result.items[#result.items + 1] = { vim.fn.fnamemodify(api.nvim_buf_get_name(item.bufnr), ":t"),
            item.lnum, item.col, item.text, item.type, item.valid }
        end
        trace[name .. "/" .. tostring(marked)] = result
      end
    end
  end
end

for _, part in ipairs({ "cword", "cWORD", "cfile", "cline" }) do
  local p, buf = run()
  p["original_" .. part] = "original-" .. part
  actions["insert_original_" .. part](buf)
  trace["insert_original_" .. part] = p:_get_prompt()
  actions.close(buf)
end

do
  local p, buf = run()
  p.sorter.tags, p.sorter._delimiter = { Class = 1, Constant = 1, Struct = 1 }, ":"
  local saved = vim.fn.complete
  vim.fn.complete = function(col, matches)
    table.sort(matches)
    trace["tags/" .. state.get_current_line()] = { col, matches }
  end
  for _, line in ipairs({ "", ":c", "tr", ":class: ", "^:s" }) do
    require("telescope.state").set_global_key("current_line", line)
    actions.complete_tag(buf)
  end
  vim.fn.complete = saved
  actions.close(buf)
end

do
  local p, buf = run()
  local saved = vim.fn.getmousepos
  local at = { winid = p.results_win, line = 2 }
  vim.fn.getmousepos = function() return at end
  actions.mouse_click(buf)
  assert(vim.wait(1500, function() return p:get_selection().id == 2 end, 2))
  trace["mouse_click"] = current(p)
  local chosen
  actions.select_default:replace(function()
    chosen = p:get_selection().id
    actions.close(buf)
  end)
  at.line = 4
  actions.double_mouse_click(buf)
  assert(vim.wait(1500, function() return chosen ~= nil end, 2))
  trace["double_mouse_click"] = chosen
  vim.fn.getmousepos = saved
end

local function origin()
  vim.cmd("silent! tabonly")
  vim.cmd("silent! only")
  vim.cmd.enew()
  api.nvim_buf_set_lines(0, 0, -1, false, { "source text", "source second" })
  vim.bo.modified = false
  api.nvim_win_set_cursor(0, { 1, 3 })
  return api.nvim_get_current_win(), api.nvim_get_current_buf()
end
local function window_result()
  local config = api.nvim_win_get_config(0)
  return { filename = vim.fn.fnamemodify(api.nvim_buf_get_name(0), ":t"),
    cursor = api.nvim_win_get_cursor(0), tabs = #api.nvim_list_tabpages(),
    windows = #api.nvim_tabpage_list_wins(0), listed = vim.bo.buflisted, floating = config.relative ~= "" }
end
for _, mode in ipairs({ "select_default", "select_horizontal", "select_vertical", "select_tab", "select_drop",
  "select_tab_drop", "file_edit", "file_split", "file_vsplit", "file_tab", "leftabove new", "rightbelow vnew",
  "topleft new", "botright vnew" }) do
  for _, as_buffer in ipairs({ false, true }) do
    local win, old = origin()
    local item = entries()[1]
    if as_buffer then
      item.bufnr = vim.fn.bufadd(item.filename)
      vim.fn.bufload(item.bufnr)
      vim.bo[item.bufnr].buflisted = false
    end
    local count = 0
    local p, buf = run({
      push_cursor_on_edit = true,
      push_tagstack_on_edit = true,
      get_selection_window = function(self, entry)
        assert(self:get_selection() == entry)
        count = count + 1
        return 0
      end,
    }, { item })
    local length = vim.fn.gettagstack(win).length
    if mode:find(" ") then require("telescope.actions.set").edit(buf, mode) else actions[mode](buf) end
    local result = window_result()
    result.target_calls, result.tags = count, vim.fn.gettagstack(win).length - length
    result.closed = state.get_current_picker(buf) == nil
    trace["open/" .. mode .. "/" .. tostring(as_buffer)] = result
  end
end

-- Unsaved buffers, missing or malformed entries and offset-free results
-- exercise the same default edit action as search and extension pickers.
for _, token in ipairs({ "same", "other", "no_position", "zero_col", "bufnr", "empty", "blank", "callback" }) do
  for _, hidden in ipairs({ false, true }) do
    local win, old = origin()
    local prev_hidden, before = vim.o.hidden, vim.notify
    local source = dir .. "/editing-" .. token .. "-" .. tostring(hidden) .. ".txt"
    api.nvim_buf_set_name(old, source)
    api.nvim_buf_set_lines(old, 0, 0, false, { "unsaved text" })
    api.nvim_win_set_cursor(win, { 2, 2 })
    local messages, marker, called = {}, {}, 0
    local opts = { cache_picker = false, push_cursor_on_edit = true, push_tagstack_on_edit = true,
      get_selection_window = function()
        called = called + 1
        if token == "callback" then error(marker) end
        return 0
      end }
    local item = { ordinal = "row", display = "row" }
    if token == "bufnr" then
      item.bufnr, item.lnum, item.col = old, 1, 4
    elseif token ~= "blank" then
      item.path = token == "other" and dir.."/beta.txt" or source
      if token ~= "no_position" then item.lnum, item.col = 1, token == "zero_col" and 0 or 3 end
    end
    vim.o.hidden = hidden
    local p, prompt = run(opts, token == "empty" and {} or { item })
    local len = vim.fn.gettagstack(win).length
    vim.notify = function(msg, level, o) messages[#messages+1] = { level, msg, o and o.title } end
    local ok, err = pcall(actions.select_default, prompt)
    vim.notify = before
    local open = api.nvim_buf_is_valid(prompt)
    trace["edit/" .. token .. "/" .. tostring(hidden)] = {
      window_result(), ok, err == marker, open, messages, called,
      vim.fn.gettagstack(win).length - len, vim.bo[old].modified, api.nvim_buf_get_lines(old, 0, 1, false)[1]
    }
    if open then actions.close(prompt) end
    vim.o.hidden = prev_hidden
    api.nvim_buf_delete(old, { force = true })
  end
end

do
  local _, old = origin()
  vim.cmd.vnew()
  local requested = api.nvim_get_current_win()
  vim.cmd.wincmd("p")
  local p, buf = run({ get_selection_window = function() return requested end }, { entries()[1] })
  actions.select_default(buf)
  trace["selection_window"] = { api.nvim_get_current_win() == requested, window_result() }
end

do
  local _, old = origin()
  local p, buf = run({}, { { ordinal = "row", display = "row", value = dir .. "/beta.txt:3:2" } })
  actions.select_default(buf)
  trace["open/value-position"] = window_result()
end

do
  local _, old = origin()
  local p, buf = run({}, { { ordinal = "row", display = "row", value = "let g:telescope_ship_fixture = 42" } })
  actions.set_command_line(buf)
  trace["set_command_line"] = { vim.g.telescope_ship_fixture, vim.fn.histget("cmd", -1) }
end

do
  local _, old = origin()
  local input = vim.fn.input
  vim.fn.input = function(_, text) return text .. " updated" end
  local row = { ordinal = "row", display = "row", value = "x", content = "example" }
  local p, buf = run({}, { row })
  actions.edit_register(buf)
  local actual = { row.content, vim.fn.getreg("x") }
  -- The pinned Neovim crashes on nvim_paste from a headless -l chunk.
  -- Capture the exact API arguments, still using real register contents.
  local paste = api.nvim_paste
  api.nvim_paste = function(value, crlf, phase) actual[3] = { value, crlf, phase } end
  actions.paste_register(buf)
  api.nvim_paste = paste
  trace["register"] = actual
  vim.fn.input = input
end

do
  local _, old = origin()
  local item = { ordinal = "row", display = "row", value = { "λ" } }
  local p, buf = run({}, { item })
  actions.insert_symbol(buf)
  assert(vim.wait(1500, function() return api.nvim_get_current_line():find("λ", 1, true) ~= nil end, 2))
  trace["insert_symbol"] = { api.nvim_get_current_line(), api.nvim_win_get_cursor(0) }
end

do
  local _, old = origin()
  local p, buf = run({}, { { ordinal = "row", display = "row", value = "picked" } })
  local value = actions.insert_value(buf)
  assert(vim.wait(1500, function() return state.get_current_picker(buf) == nil end, 2))
  trace["insert_value"] = { value, api.nvim_get_current_line() }
end


for _, multi in ipairs({ false, true }) do
  local _, old = origin()
  local rows, handles = entries(), {}
  for i, item in ipairs(rows) do
    local b = api.nvim_create_buf(true, true)
    api.nvim_buf_set_name(b, dir .. "/scratch-" .. i)
    handles[i], item.bufnr = b, b
  end
  local p, buf = run({}, rows)
  if multi then
    actions.toggle_selection(buf)
    actions.move_selection_worse(buf)
    actions.move_selection_worse(buf)
    actions.toggle_selection(buf)
  end
  actions.delete_buffer(buf)
  local result = { remaining = #p.finder.results, marked = #p:get_multi_selection(), valid = {} }
  for _, b in ipairs(handles) do result.valid[#result.valid + 1] = api.nvim_buf_is_valid(b) end
  trace["delete_buffer/" .. tostring(multi)] = result
  actions.close(buf)
  for _, b in ipairs(handles) do if api.nvim_buf_is_valid(b) then api.nvim_buf_delete(b, {}) end end
end

for _, multi in ipairs({ false, true }) do
  local _, old = origin()
  local rows = entries()
  for i, item in ipairs(rows) do
    local name = ({ "a", "b", "C", "D" })[i]
    item.bufnr = vim.fn.bufadd(item.filename)
    vim.fn.bufload(item.bufnr)
    api.nvim_buf_set_mark(item.bufnr, name, 1, 0, {})
    item.ordinal = name .. " row " .. i
  end
  local p, buf = run({}, rows)
  if multi then
    actions.toggle_selection(buf)
    actions.move_selection_worse(buf)
    actions.move_selection_worse(buf)
    actions.toggle_selection(buf)
  end
  actions.delete_mark(buf)
  local result = { remaining = #p.finder.results, marked = #p:get_multi_selection(), marks = {} }
  for i, item in ipairs(rows) do
    local name = item.ordinal:sub(1, 1)
    result.marks[name] = api.nvim_buf_get_mark(item.bufnr, name)[1]
  end
  trace["delete_mark/" .. tostring(multi)] = result
  actions.close(buf)
end

do
  origin()
  local rows = entries()
  local cache = { rows[1].value, rows[2].value, rows[3].value, rows[4].value }
  local p, buf = run({ cache_picker = false }, rows)
  require("telescope.state").set_global_key("cached_pickers", cache)
  actions.move_selection_worse(buf)
  actions.remove_selected_picker(buf)
  trace["remove_selected_picker"] = { #cache, cache[2] == rows[3].value, #p.finder.results }
  require("telescope.state").set_global_key("cached_pickers", {})
  actions.close(buf)
end

do
  origin()
  local rows = { entries()[1] }
  local cache = { rows[1].value }
  local p, buf = run({ cache_picker = false }, rows)
  require("telescope.state").set_global_key("cached_pickers", cache)
  actions.remove_selected_picker(buf)
  trace["remove_last_picker"] = { #cache, state.get_current_picker(buf) == nil }
  if state.get_current_picker(buf) then actions.close(buf) end
end

for _, speed in ipairs({ 1, 2.5, 3 }) do
  origin()
  local p, buf = run({ layout_config = { scroll_speed = speed } })
  local moves = {}
  for _, name in ipairs({ "results_scrolling_down", "results_scrolling_up", "results_scrolling_up" }) do
    actions[name](buf)
    moves[#moves + 1] = current(p)
  end
  trace["result-scroll/" .. speed] = moves
  local status = require("telescope.state").get_status(buf)
  local saved = status.layout.preview
  status.layout.preview = { winid = p.results_win }
  local delta = {}
  p.previewer = {
    scroll_fn = function(_, amount) delta[#delta + 1] = { "vertical", amount } end,
    scroll_horizontal_fn = function(_, amount) delta[#delta + 1] = { "horizontal", amount } end,
  }
  for _, dir in ipairs({ "up", "down", "left", "right" }) do actions["preview_scrolling_" .. dir](buf) end
  trace["preview-scroll/" .. speed] = delta
  status.layout.preview, p.previewer = saved, nil
  local directions = {}
  p.cycle_previewers = function(_, step) directions[#directions + 1] = step end
  actions.cycle_previewers_prev(buf)
  actions.cycle_previewers_next(buf)
  trace["preview-cycle/" .. speed] = directions
  actions.close(buf)
end

for _, only in ipairs({ true, false }) do
  origin()
  local p, buf = run()
  for _, mode in ipairs({ "n", "i" }) do
    for _, mapping in ipairs(api.nvim_buf_get_keymap(buf, mode)) do
      pcall(api.nvim_buf_del_keymap, buf, mode, mapping.lhs)
    end
    for i, name in ipairs({ "zeta", "alpha", "two", "which_key", "nop", "beta" }) do
      vim.keymap.set(mode, tostring(i), function() end, { buffer = buf, desc = "telescope|" .. name })
    end
  end
  local opts = { name_width = 10, max_height = 5, column_indent = 3, only_show_current_mode = only }
  actions.which_key(buf, opts)
  local hints = vim.fn.bufnr("_TelescopeWhichKey")
  local text = api.nvim_buf_get_lines(hints, 0, -1, false)
  trace["hints/" .. tostring(only)] = { lines = text, rows = opts.num_rows, options = {
    opts.keybind_width, opts.line_padding, opts.separator, opts.zindex, opts.close_with_action } }
  actions.which_key(buf, opts)
  actions.close(buf)
end

-- Exercise the legacy edit/select precedence separately from upstream's
-- unmodified pending spec. Both a previously captured mapping and a direct
-- invocation must honor replacements made after the key was registered.
do
  local set = require("telescope.actions.set")
  set._clear()
  local captured = actions.select_default
  set.edit:replace(function(_, operation) return "file/" .. operation end)
  local first, second = captured(), actions.file_vsplit()
  set.select:replace(function(_, operation) return "select/" .. operation end)
  trace["nested-selection-replacement"] = { first, second, captured(), actions.select_tab(), actions.file_edit() }
  set._clear()
end

vim.fn.writefile({ vim.json.encode(trace) }, dir .. "/" .. kind .. ".json")
