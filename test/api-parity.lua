-- Differential API probes for api-parity.py. Each runtime gets a fresh process.
local FX, OUT = vim.env.PARITY_FX, vim.env.PARITY_OUT
vim.o.columns, vim.o.lines = 160, 50
vim.cmd.cd(FX)
vim.cmd("runtime! plugin/**/*.lua")
local telescope = require("telescope")
assert((debug.getinfo(telescope.setup, "S").what == "C") == (vim.env.PARITY_KIND == "native"))
telescope.setup({})
local res = {}
local function ser(v, depth)
  depth = depth or 0
  local t = type(v)
  if t == "function" then
    return "<fn>"
  end
  if t == "number" then
    if v ~= v then
      return "nan"
    end
    if v == math.huge or v == -math.huge then
      return tostring(v)
    end
    return string.format("%.17g", v)
  end
  if t == "string" then
    return string.format("%q", (v:gsub(vim.pesc(FX), "<FX>")))
  end
  if t ~= "table" then
    return tostring(v)
  end
  assert(depth <= 10, "cycle or unexpected probe depth")
  local keys = {}
  for k in pairs(v) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b)
    return tostring(a) < tostring(b)
  end)
  local parts = {}
  for _, k in ipairs(keys) do
    if not (type(k) == "string" and k:match("^_")) then
      parts[#parts + 1] = ser(k) .. "=" .. ser(v[k], depth + 1)
    end
  end
  return "{" .. table.concat(parts, ",") .. "}"
end
local function probe(name, fn)
  assert(res[name] == nil, "duplicate probe " .. name)
  local ok, r = pcall(fn)
  if not ok then
    assert(
      name:match("^layout%.")
        or name:match("^resolve%.")
        or name == "extensions.missing"
        or name == "cursor.no_window"
        or name == "sorter.bad_index"
        or name == "sorter.missing_filter",
      name .. " failed: " .. tostring(r)
    )
  end
  res[name] = ok and ser(r)
    or ("ERROR: " .. tostring(r):gsub("^[^\n]-:%d+: ", ""):gsub("\n.*", ""):gsub(vim.pesc(FX), "<FX>"))
end

-- deterministic pseudo random
local seed = 12345
local function rnd(n)
  seed = (seed * 48271) % 2147483647
  return seed % n
end
local alphabet = { "a", "b", "c", "A", "B", "/", "_", "-", ".", " ", "1", "x", "é", "🙂", "\\", ":", "*", "?" }
local function rstr(max)
  local t = {}
  for _ = 1, rnd(max) + 1 do
    t[#t + 1] = alphabet[rnd(#alphabet) + 1]
  end
  return table.concat(t)
end

-- 1. sorters: every constructor, 400 random prompt/line pairs + edge cases
local sorters = require("telescope.sorters")
local pairs_ = {
  { "", "" },
  { "", "abc" },
  { "abc", "" },
  { "a", "a" },
  { "ab", "a b" },
  { "fb", "foo/bar.lua" },
  { "FB", "foo/bar.lua" },
  { "src alp", "src/alpha.lua" },
  { "!alpha", "src/alpha.lua" },
  { "^src", "src/a" },
  { "lua$", "a.lua" },
  { "'exact", "an exact match" },
  { "a b c", "abc" },
  { "🙂", "x🙂y" },
  { "é", "café" },
}
for _ = 1, 400 do
  pairs_[#pairs_ + 1] = { rstr(6), rstr(30) }
end
for _, name in ipairs({
  "get_generic_fuzzy_sorter",
  "get_fuzzy_file",
  "get_fzy_sorter",
  "get_levenshtein_sorter",
  "get_substr_matcher",
  "fuzzy_with_index_bias",
  "highlighter_only",
  "empty",
}) do
  local s = sorters[name]({})
  if s._init then
    s:_init()
  end
  for i, pr in ipairs(pairs_) do
    probe(("sorter.%s.%03d"):format(name, i), function()
      local score = s:scoring_function(pr[1], pr[2], { ordinal = pr[2], index = i % 23 + 1 })
      local hl = s.highlighter and s:highlighter(pr[1], pr[2]) or nil
      return { score, hl }
    end)
  end
end
-- prefilter / tags sorter
-- Exercise the filtered branch of the upstream multiple-match example.
probe("sorter.missing_filter", function()
  return sorters.get_fuzzy_file():score("abcdef", { ordinal = "exercises/generics/README.md" })
end)
probe("sorter.filter_callback", function()
  local sorter = sorters.get_fuzzy_file()
  local function filtered(entry)
    return entry.ordinal
  end
  return {
    sorter:score("generics", { ordinal = "exercises/generics/generics2.rs" }, nil, filtered),
    sorter:score("abcdef", { ordinal = "exercises/generics/README.md" }, nil, filtered),
  }
end)
probe("sorter.bad_index", function()
  return sorters.fuzzy_with_index_bias({}):scoring_function("a", "abc", {})
end)
probe("sorter.prefilter", function()
  local s = sorters.prefilter({ sorter = sorters.get_generic_fuzzy_sorter(), tag = "kind" })
  return {
    s:scoring_function("kind:x abc", "abc", { kind = "x", ordinal = "abc" }),
    s:scoring_function("kind:y abc", "abc", { kind = "x", ordinal = "abc" }),
  }
end)

-- 2. path display: every variant x 60 paths
local utils = require("telescope.utils")
local paths = {
  FX .. "/src/alpha.lua",
  "src/alpha.lua",
  "/usr/share/nvim/runtime/lua/vim/_editor.lua",
  "a",
  "/",
  "~/x/y.txt",
  "dir with space/file name.txt",
  "./rel/./path/../x.lua",
  "C:/win/path.txt",
  "deep/a/b/c/d/e/f/g/leaf.txt",
  "x/🙂/é/ü.lua",
  "noext",
  ".hidden/.file",
  "trailing/",
}
for _ = 1, 46 do
  paths[#paths + 1] = rstr(40)
end
local displays = {
  "hidden",
  "tail",
  "absolute",
  "smart",
  "shorten",
  "truncate",
  "filename_first",
  { "tail", "hidden" },
  { shorten = 2 },
  { shorten = { len = 1, exclude = { 1, -1 } } },
  { truncate = 3 },
  { filename_first = { reverse_directories = true } },
  { "absolute", "tail" },
  {},
  function(_, p)
    return "custom:" .. p
  end,
}
for di, pd in ipairs(displays) do
  for pi, p in ipairs(paths) do
    probe(("path_display.%02d.%02d"):format(di, pi), function()
      local s, style =
        utils.transform_path({ path_display = type(pd) == "string" and { pd } or pd, cwd = FX, __length = 40 }, p)
      return { s, style }
    end)
  end
end
for pi, p in ipairs(paths) do
  probe("utils.path_tail." .. pi, function()
    return utils.path_tail(p)
  end)
  probe("utils.path_smart." .. pi, function()
    return utils.path_smart(p)
  end)
  probe("utils.is_path_hidden." .. pi, function()
    return utils.is_path_hidden({ path_display = { "hidden" } }, p)
  end)
end
probe("utils.max_split", function()
  return { utils.max_split("a,b,c,d", ",", 2), utils.max_split("a,b", ",", 0), utils.max_split("a", ",", 5) }
end)
probe("utils.filter_symbols", function()
  return utils.filter_symbols({ { kind = "Function" }, { kind = "Variable" } }, { symbols = "function" })
end)
probe("utils.diag_type_hl", function()
  return { utils.get_devicons and select(1, utils.get_devicons("a.lua", false)) }
end)

-- 3. entry display (inside an open picker, as in real use)
local host = require("telescope.pickers").new(
  {},
  { finder = require("telescope.finders").new_table({ results = { "host" } }) }
)
host:find()
vim.wait(2000, function()
  return require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf()) ~= nil
end, 10)
vim.wait(300)
local entry_display = require("telescope.pickers.entry_display")
local configs = {
  { separator = " ", items = { { width = 5 }, { remaining = true } } },
  { separator = "│", items = { { width = 0.3 }, { width = 4, right_justify = true }, { remaining = true } } },
  { separator = "", hl_chars = { ["|"] = "TelescopeBorder" }, items = { { width = 10 }, { width = 10 } } },
}
for ci, c in ipairs(configs) do
  local disp = entry_display.create(c)
  for i = 1, 30 do
    probe(("entry_display.%d.%02d"):format(ci, i), function()
      local s, hl = disp({ rstr(12), { rstr(8), "Error" }, rstr(20) })
      return { s, hl }
    end)
  end
end
-- 4. make_entry: representative generators and inputs
local make_entry = require("telescope.make_entry")
local function entry_view(e)
  if not e then
    return "nil"
  end
  local d, hl = e.display, nil
  if type(d) == "function" then
    d, hl = d(e)
  end
  return {
    ordinal = e.ordinal,
    display = d,
    hl = hl,
    filename = e.filename,
    path = e.path,
    lnum = e.lnum,
    col = e.col,
    text = e.text,
    value = type(e.value) == "table" and "<tbl>" or e.value,
    bufnr = e.bufnr and "bufnr" or nil,
    kind = e.kind,
  }
end
local gens = {
  gen_from_string = { "plain", "with spaces", "" },
  gen_from_file = { "src/alpha.lua", FX .. "/README.txt", "dir with space/file name.txt", "x/🙂.lua" },
  gen_from_vimgrep = {
    "src/alpha.lua:2:4:-- needle in alpha",
    "README.txt:1:13:readme with needle",
    "weird:name.txt:3:1:x:y",
    "nocols.txt:5:text",
  },
  gen_from_git_commits = { "abc1234 first commit", "deadbee feat(x): thing" },
  gen_from_git_stash = { "stash@{0}: WIP on main: abc first" },
  gen_from_git_status = {
    " M src/beta.lua",
    "?? untracked.txt",
    "A  staged.txt",
    "R  old -> new",
    "MM both.txt",
    "UU conflict.txt",
  },
}
for gen, inputs in pairs(gens) do
  local maker = make_entry[gen]({ cwd = FX })
  for i, input in ipairs(inputs) do
    probe(("make_entry.%s.%d"):format(gen, i), function()
      return entry_view(maker(input))
    end)
    for _, pd in ipairs({ "tail", "smart", { "truncate" } }) do
      probe(("make_entry.%s.%d.%s"):format(gen, i, vim.inspect(pd):gsub("%s", "")), function()
        return entry_view(
          make_entry[gen]({ cwd = FX, path_display = type(pd) == "string" and { pd } or pd })(input)
        )
      end)
    end
  end
end
local qf_items = {
  { filename = FX .. "/src/alpha.lua", lnum = 2, col = 4, text = "needle", type = "E" },
  { bufnr = 0, lnum = 1, col = 1, text = "", type = "" },
  { filename = "rel/x.lua", lnum = 0, col = 0, text = "  padded  ", type = "W" },
}
for i, item in ipairs(qf_items) do
  probe("make_entry.gen_from_quickfix." .. i, function()
    return entry_view(make_entry.gen_from_quickfix({ cwd = FX })(item))
  end)
  probe("make_entry.gen_from_quickfix.trim." .. i, function()
    return entry_view(make_entry.gen_from_quickfix({ cwd = FX, trim_text = true, show_line = false })(item))
  end)
end
local symbols = {
  { filename = FX .. "/cpp/main.cpp", lnum = 2, col = 15, kind = "Function", text = "[Function] helper" },
  { filename = FX .. "/cpp/shapes.h", lnum = 6, col = 8, kind = "Struct", text = "[Struct] Square" },
}
for i, s in ipairs(symbols) do
  probe("make_entry.gen_from_lsp_symbols." .. i, function()
    return entry_view(make_entry.gen_from_lsp_symbols({ cwd = FX })(s))
  end)
end
probe("make_entry.gen_from_diagnostics", function()
  return entry_view(make_entry.gen_from_diagnostics({ cwd = FX })({
    filename = FX .. "/src/beta.lua",
    lnum = 1,
    col = 1,
    text = "msg",
    type = "ERROR",
    bufnr = 0,
  }))
end)
probe("make_entry.gen_from_registers", function()
  vim.fn.setreg("z", "zz\nline2")
  return entry_view(make_entry.gen_from_registers({})("z"))
end)
probe("make_entry.gen_from_keymaps", function()
  return entry_view(
    make_entry.gen_from_keymaps({})({ mode = "n", lhs = " x", rhs = ":echo<CR>", desc = "d", buffer = 0 })
  )
end)
probe("make_entry.gen_from_highlights", function()
  return entry_view(make_entry.gen_from_highlights({})("Normal"))
end)
probe("make_entry.gen_from_buffer_lines", function()
  return entry_view(make_entry.gen_from_buffer_lines({ bufnr = 0 })({ bufnr = 0, lnum = 3, text = "line three" }))
end)
probe("make_entry.gen_from_marks", function()
  return entry_view(make_entry.gen_from_marks({})({
    line = "  a      2    0 -- needle",
    lnum = 2,
    col = 0,
    filename = FX .. "/src/alpha.lua",
  }))
end)
probe("make_entry.gen_from_vimoptions", function()
  return entry_view(
    make_entry.gen_from_vimoptions({})({ name = "tabstop", scope = "buf", type = "number", default = 8, value = 8 })
  )
end)
probe("make_entry.gen_from_commands", function()
  return entry_view(make_entry.gen_from_commands({})({
    name = "Foo",
    bang = true,
    nargs = "*",
    complete = "file",
    definition = "echo",
    addr = "lines",
  }))
end)
probe("make_entry.gen_from_autocommands", function()
  return entry_view(make_entry.gen_from_autocommands({})({
    event = "BufRead",
    group_name = "g",
    pattern = "*.lua",
    command = "echo",
    desc = "",
  }))
end)
probe("make_entry.gen_from_lsp_diagnostics", function()
  return type(make_entry.gen_from_lsp_diagnostics)
end)
probe("make_entry.gen_from_buffer", function()
  local b = vim.fn.bufadd(FX .. "/src/alpha.lua")
  vim.fn.bufload(b)
  return entry_view(
    make_entry.gen_from_buffer({ bufnr_width = 3 })({ bufnr = b, flag = "%a", info = vim.fn.getbufinfo(b)[1] })
  )
end)
probe("make_entry.gen_from_tagfile", function()
  return type(make_entry.gen_from_tagfile)
end)
for i, line in ipairs({
  "ls (1)               - list directory contents",
  "printf (3)           - formatted output",
}) do
  probe("make_entry.gen_from_apropos." .. i, function()
    return entry_view(make_entry.gen_from_apropos({ sections = { "ALL" } })(line))
  end)
end
for i, line in ipairs({
  'alpha\tsrc/alpha.lua\t/^function M.alpha() return 1 end$/;"\tf',
  'beta\tsrc/beta.lua\t/^local beta$/;"\tkind:v',
  "h\tfile.hs\t12",
}) do
  for _, o in ipairs({
    {},
    { show_kind = false },
    { only_sort_tags = true },
    { show_line = false },
    { fname_width = 10 },
  }) do
    probe("make_entry.gen_from_ctags_ok." .. i .. vim.inspect(o):gsub("%s", ""), function()
      return entry_view(
        make_entry.gen_from_ctags(vim.tbl_extend("force", { cwd = FX, bufnr = vim.api.nvim_get_current_buf() }, o))(
          line
        )
      )
    end)
  end
end
probe("make_entry.gen_from_treesitter", function()
  return type(make_entry.gen_from_treesitter)
end)

require("telescope.actions").close(host.prompt_bufnr)
vim.wait(200)
-- 5. layout strategies: every strategy x sizes x configs
local pickers = require("telescope.pickers")
local strategies = require("telescope.pickers.layout_strategies")
local sizes =
  { { 20, 8 }, { 40, 12 }, { 80, 24 }, { 120, 40 }, { 160, 50 }, { 300, 100 }, { 60, 60 }, { 200, 15 } }
local lcs = {
  {},
  { prompt_position = "top" },
  { mirror = true },
  { width = 0.4, height = 0.9 },
  { width = 50, height = 20 },
  { preview_cutoff = 1 },
  { preview_cutoff = 1000 },
  { width = { 0.5, max = 70 }, height = { padding = 2 } },
  { width = { 0.5, min = 30 } },
  { preview_width = 0.7 },
  { preview_height = 0.2 },
  { anchor = "SW" },
  { anchor = "E" },
  { anchor_padding = 3 },
  { flip_columns = 100 },
  { flip_lines = 20 },
}
for _, sname in ipairs({ "horizontal", "vertical", "center", "flex", "bottom_pane", "cursor", "current_buffer" }) do
  for si, sz in ipairs(sizes) do
    for li, lc in ipairs(lcs) do
      -- Check invalid keys individually so Lua hash iteration order cannot
      -- choose which of two invalid keys appears in an error.
      if sname == "current_buffer" and lc.width and lc.height then
        lc = { width = lc.width }
      end
      for _, preview in ipairs({ true, false }) do
        for _, border in ipairs({ true, false }) do
          probe(("layout.%s.%d.%02d.%s.%s"):format(sname, si, li, tostring(preview), tostring(border)), function()
            local p = pickers.new(
              { layout_strategy = sname, layout_config = vim.deepcopy(lc), border = border },
              { finder = require("telescope.finders").new_table({ results = {} }) }
            )
            p.original_win_id = vim.api.nvim_get_current_win()
            p.previewer = preview and {} or nil
            return strategies[sname](p, sz[1], sz[2], p.layout_config)
          end)
        end
      end
    end
  end
end

probe("cursor.no_window", function()
  local p = pickers.new(
    { layout_strategy = "cursor" },
    { finder = require("telescope.finders").new_table({ results = {} }) }
  )
  return strategies.cursor(p, 80, 24, p.layout_config)
end)
-- 6. action composition, mappings helpers, history
local actions = require("telescope.actions")
local mt = require("telescope.actions.mt")
probe("actions.compose", function()
  local log = {}
  local a = mt.transform_mod({
    one = function()
      log[#log + 1] = "one"
    end,
    two = function()
      log[#log + 1] = "two"
    end,
  })
  local c = a.one + a.two
  c(0)
  a.one:enhance({
    pre = function()
      log[#log + 1] = "pre"
    end,
    post = function()
      log[#log + 1] = "post"
    end,
  })
  a.one(0)
  a.two:replace(function()
    log[#log + 1] = "replaced"
  end)
  a.two(0)
  a.two:replace_if(function()
    return true
  end, function()
    log[#log + 1] = "rif"
  end)
  a.two(0)
  a.two:clear()
  a.two(0)
  return log
end)
probe("actions.names", function()
  local t = {}
  for k, v in pairs(actions) do
    t[#t + 1] = k .. ":" .. type(v)
  end
  table.sort(t)
  return t
end)
probe("actions.state.select_key_to_edit_key", function()
  local s = require("telescope.actions.state")
  return {
    s.select_key_to_edit_key("default"),
    s.select_key_to_edit_key("horizontal"),
    s.select_key_to_edit_key("vertical"),
    s.select_key_to_edit_key("tab"),
    s.select_key_to_edit_key("drop"),
    s.select_key_to_edit_key("tab drop"),
  }
end)
probe("history", function()
  local h = require("telescope.actions.history").get_simple_history()
  return { type(h), h and h.limit }
end)
probe("config.values.mappings.i", function()
  local m = require("telescope.config").values.mappings or {}
  local keys = {}
  for mode, tbl in pairs(m) do
    for k in pairs(tbl) do
      keys[#keys + 1] = mode .. k
    end
  end
  table.sort(keys)
  return keys
end)
probe("mappings.default_mappings", function()
  local dm = require("telescope.mappings").default_mappings
  local out = {}
  for mode, tbl in pairs(dm or {}) do
    for k, v in pairs(tbl) do
      local name = type(v) == "string" and v or (type(v) == "table" and (v.name or v[1] and ser(v[1])) or type(v))
      out[#out + 1] = mode .. " " .. k .. " " .. tostring(name)
    end
  end
  table.sort(out)
  return out
end)

-- 7. resolver and themes
local resolve = require("telescope.config.resolve")
for i, v in ipairs({
  0.5,
  1,
  10,
  300,
  { 0.5, max = 40 },
  { 0.5, min = 90 },
  { padding = 3 },
  function(_, c, l)
    return c - l
  end,
  -1,
  0,
}) do
  for _, sz in ipairs({ { 80, 24 }, { 200, 60 } }) do
    probe(("resolve.width.%d.%d"):format(i, sz[1]), function()
      return resolve.resolve_width(v)(nil, sz[1], sz[2])
    end)
    probe(("resolve.height.%d.%d"):format(i, sz[1]), function()
      return resolve.resolve_height(v)(nil, sz[1], sz[2])
    end)
  end
end
for _, t in ipairs({ "get_dropdown", "get_ivy", "get_cursor" }) do
  probe("themes." .. t, function()
    return require("telescope.themes")[t]({ x = 1, layout_config = { width = 3 } })
  end)
end

-- 8. finders through the public picker API
local finders = require("telescope.finders")
local state = require("telescope.actions.state")
local function drive(finder, prompt)
  local p = pickers.new(
    { default_text = prompt },
    { finder = finder, sorter = require("telescope.config").values.generic_sorter({}) }
  )
  p:find()
  local cur
  vim.wait(3000, function()
    cur = state.get_current_picker(vim.api.nvim_get_current_buf())
    return cur
  end, 10)
  local last, since = -1, vim.uv.now()
  vim.wait(8000, function()
    local n = cur.manager and cur.manager:num_results() or -1
    if n ~= last then
      last, since = n, vim.uv.now()
    end
    return vim.uv.now() - since > 400
  end, 10)
  local out = {}
  for e in cur.manager:iter() do
    out[#out + 1] = e.ordinal
  end
  actions.close(cur.prompt_bufnr)
  vim.wait(100)
  return out
end
probe("finder.new_table", function()
  return drive(finders.new_table({ results = { "alpha", "beta", "gamma", "alphabet" } }), "alp")
end)
probe("finder.new_table.entry_maker", function()
  return drive(
    finders.new_table({
      results = { { 1, "one" }, { 2, "two" } },
      entry_maker = function(x)
        return { value = x, display = x[2], ordinal = x[2] .. x[1] }
      end,
    }),
    ""
  )
end)
probe("finder.new_oneshot_job", function()
  return drive(finders.new_oneshot_job({ "printf", "a\\nb\\nab\\n" }, {}), "a")
end)
probe("finder.new_job", function()
  return drive(
    finders.new_job(function(prompt)
      return { "printf", "%s\\n", "x" .. (prompt or ""), "y" .. (prompt or "") }
    end, nil, nil, FX),
    "q"
  )
end)
probe("finder.new_dynamic", function()
  return drive(
    finders.new_dynamic({
      fn = function(prompt)
        return { prompt .. "1", prompt .. "2" }
      end,
    }),
    "z"
  )
end)
probe("finder.new_async_job", function()
  return drive(
    finders.new_async_job({
      command_generator = function(prompt)
        return { "printf", "%s\\n", "async" .. prompt }
      end,
    }),
    "w"
  )
end)

-- 9. picker methods
probe("picker.symbol_action", function()
  local api = vim.api
  local dir = FX .. "/symbols"
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ vim.json.encode({ { "🙂", "smile" } }) }, dir .. "/emoji.json")
  api.nvim_buf_set_lines(0, 0, -1, false, { "local beta" })
  api.nvim_win_set_cursor(0, { 1, 0 })
  require("telescope.builtin").symbols({ initial_mode = "normal", symbol_path = dir, sources = { "emoji" } })
  local p = require("telescope.actions.state").get_current_picker(api.nvim_get_current_buf())
  assert(vim.wait(3000, function()
    return p:get_selection() ~= nil
  end, 10))
  local invoked = false
  actions.insert_symbol:enhance({
    pre = function()
      invoked = true
    end,
  })
  actions.select_default(p.prompt_bufnr)
  assert(
    vim.wait(3000, function()
      return api.nvim_get_current_line() == "l🙂ocal beta"
    end, 10),
    api.nvim_get_current_line()
  )
  local line = api.nvim_get_current_line()
  vim.bo.modified = false
  return { invoked, line }
end)
probe("picker.selection_display", function()
  local calls = {}
  local picker = pickers.new({ initial_mode = "normal" }, {
    finder = finders.new_table({
      results = { "first", "second" },
      entry_maker = function(value)
        return {
          value = value,
          ordinal = value,
          display = function(entry)
            calls[#calls + 1] = entry.value
            return entry.value .. #calls
          end,
        }
      end,
    }),
  })
  picker:find()
  assert(vim.wait(3000, function()
    return picker:get_selection() ~= nil
  end, 10))
  picker:move_selection(-1)
  actions.close(picker.prompt_bufnr)
  return { calls, picker.stats.display_fn }
end)
probe("picker.methods", function()
  local p = pickers.new({}, {
    finder = finders.new_table({ results = { "one", "two", "three", "four" } }),
    sorter = require("telescope.config").values.generic_sorter({}),
  })
  p:find()
  local cur
  vim.wait(3000, function()
    cur = state.get_current_picker(vim.api.nvim_get_current_buf())
    return cur
  end, 10)
  vim.wait(500)
  local log = {}
  cur:set_prompt("t")
  vim.wait(500)
  log[#log + 1] = cur:_get_prompt()
  log[#log + 1] = cur.manager:num_results()
  cur:move_selection(1)
  log[#log + 1] = state.get_selected_entry().ordinal
  cur:add_selection(cur:get_selection_row())
  log[#log + 1] = #cur:get_multi_selection()
  cur:reset_prompt("")
  vim.wait(400)
  log[#log + 1] = cur.manager:num_results()
  cur:refresh(finders.new_table({ results = { "x", "y" } }), { reset_prompt = true })
  vim.wait(600)
  log[#log + 1] = cur.manager:num_results()
  log[#log + 1] = state.get_current_line()
  cur:delete_selection(function() end)
  vim.wait(300)
  log[#log + 1] = cur.manager:num_results()
  actions.close(cur.prompt_bufnr)
  return log
end)

-- 10. extensions API
probe("extensions", function()
  local tel = require("telescope")
  local ext = tel.register_extension({
    setup = function(cfg, full)
      vim.g.__ext_setup = vim.inspect(cfg)
    end,
    exports = {
      hello = function()
        return "hi"
      end,
      other = function()
        return "o"
      end,
    },
    health = function() end,
  })
  package.loaded["telescope._extensions.parityext"] = ext
  tel.setup({ extensions = { parityext = { a = 1 } } })
  local loaded = tel.load_extension("parityext")
  return {
    type(ext),
    vim.g.__ext_setup,
    loaded.hello(),
    tel.extensions.parityext.other(),
    type(tel.extensions.parityext),
  }
end)
probe("extensions.missing", function()
  return require("telescope").load_extension("does_not_exist")
end)

-- Keep these replacements last so they cannot affect other picker tests.
probe("actions.legacy_select", function()
  local set = require("telescope.actions.set")
  set.edit:replace(function(_, arg)
    return "default_to_edit:" .. arg
  end)
  local first = actions.select_default()
  set.select:replace(function(_, arg)
    return "override_with_select:" .. arg
  end)
  return { first, actions.select_default() }
end)

local f = assert(io.open(OUT, "w"))
f:write(vim.json.encode(res))
f:close()
