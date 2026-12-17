-- External differential test, not part of the native plugin.
local upstream = assert(vim.env.UPSTREAM_DIR)
local files = {
  ["telescope.actions.layout"] = "actions/layout.lua",
  ["telescope.config.resolve"] = "config/resolve.lua",
  ["telescope.pickers.layout_strategies"] = "pickers/layout_strategies.lua",
  ["telescope.pickers.window"] = "pickers/window.lua",
  ["telescope.pickers.layout"] = "pickers/layout.lua",
  ["telescope.themes"] = "themes.lua",
}

local originals = {}
local function oracle(name)
  if not files[name] then return require(name) end
  if not originals[name] then
    local chunk = assert(loadfile(upstream .. "/lua/telescope/" .. files[name]))
    setfenv(chunk, setmetatable({ require = oracle }, { __index = _G }))
    originals[name] = chunk()
  end
  return originals[name]
end

local api = vim.api

assert(debug.getinfo(require('telescope.pickers.layout_strategies').horizontal, "S").what == "C")
assert(debug.getinfo(require('telescope.config.resolve').resolve_width, "S").what == "C")
assert(debug.getinfo(require('telescope.themes').get_dropdown, "S").what == "C")
local reference, strategies = oracle("telescope.pickers.layout_strategies"), require("telescope.pickers.layout_strategies")
local old_resolve, resolve = oracle("telescope.config.resolve"), require("telescope.config.resolve")
local old_window, window = oracle("telescope.pickers.window"), require("telescope.pickers.window")
local old_themes, themes = oracle("telescope.themes"), require("telescope.themes")
local checks, layouts = 0, 0
local function eq(a, b, label)
  if not vim.deep_equal(a, b) then
    error(("%s\nexpected %s\ngot %s"):format(label, vim.inspect(a), vim.inspect(b)), 2)
  end
  checks = checks + 1
end

eq(reference._configurations, strategies._configurations, "strategy schemas")
for name in pairs(reference._configurations) do
  eq(reference._format(name), strategies._format(name), "help for " .. name)
end
for name, config in pairs(reference._configurations) do
  for key, value in pairs(config) do
    if type(value)=="table" then
      for other, schema in pairs(reference._configurations) do
        eq(rawequal(value, schema[key]),
           rawequal(strategies._configurations[name][key], strategies._configurations[other][key]),
           "shared schema " .. name .. "." .. key .. " and " .. other .. "." .. key)
      end
    end
  end
end
local sentinel = {}
for _, v in ipairs({ sentinel, true, false, 0, "", { "─", "│" }, { "a", prompt = false },
  { false, results = "results" }, { preview = false, results = true, prompt = {} }, { results = false } }) do
  if v == sentinel then v = nil end
  for _, fallback in ipairs({ "fallback", false, { 1, 2 } }) do
    eq(old_resolve.win_option(v, fallback), resolve.win_option(v, fallback), "win_option")
  end
end

local sizes = { { 3, 2 }, { 12, 6 }, { 40, 24 }, { 79, 40 }, { 119, 39 }, { 120, 41 },
  { 149, 50 }, { 150, 60 }, { 190, 71 }, { 200, 88 }, { 251, 100 } }
local anchors = { "", "CENTER", "N", "s", "ne", "NW", "SW", "sE", "W", "e" }
local function custom(_, cols, rows) return cols / 4 + rows / 3 end
for _, size in ipairs(sizes) do
  local cols, rows = unpack(size)
  for _, anchor in ipairs(anchors) do
    local args = { anchor, 86, 31, cols, rows, 3 }
    eq(old_resolve.resolve_anchor_pos(unpack(args)), resolve.resolve_anchor_pos(unpack(args)), "anchor " .. anchor)
  end
  for _, option in ipairs({ false, 0, 0.1, 0.29, 1 / 3, 0.5, 0.8, 0.9999999999999999, 1, 9, 10000, 4.25,
    { 0.3, max = 30 }, { 0.25, min = 15 }, { padding = 1 }, { padding = 0.1 },
    { padding = { 0.75, max = 10 } }, { padding = { padding = 0.25 } }, { padding = custom }, custom,
    math.huge, { .7, max = math.huge }, { .7, min = math.huge }, { padding = math.huge } }) do
    for _, f in ipairs({ "resolve_width", "resolve_height" }) do
      local expected = { old_resolve[f](option)(nil, cols, rows) }
      local actual = { resolve[f](option)(nil, cols, rows) }
      eq(expected, actual, f .. " " .. vim.inspect(option))
    end
  end
end
for _, bad in ipairs({ true, -1, -math.huge, 0/0, {}, { 1.1, min = 3 }, { "oops" }, "1" }) do
  assert(not pcall(resolve.resolve_height, bad), "invalid height accepted")
end
for _, input in ipairs({ {"N",41,9,120,40,{1,2}}, {"S",41,9,120,40},
  {"W",41,9,120,40,false}, {"NW",41,9,120,40,"abc"}, {"E",false,9,120,40,1} }) do
  assert(not pcall(old_resolve.resolve_anchor_pos, unpack(input)))
  assert(not pcall(resolve.resolve_anchor_pos, unpack(input)), "invalid anchor accepted")
end
for _, input in ipairs({{"CENTER"}, {""}, {"N",false,"9",false,"40","2"}}) do
  eq(old_resolve.resolve_anchor_pos(unpack(input)),resolve.resolve_anchor_pos(unpack(input)),"unused coordinates")
end
-- The documented API takes one bound. Older configurations sometimes
-- supplied both; match the pinned interpreter's order on these as well.
for _, key in ipairs({"resolve_width", "resolve_height"}) do
  local opt = {0.7,min=4,max=12}
  local v = resolve[key](opt)({},140,42)
  assert(v==math.floor(0.7*(key=="resolve_width" and 140 or 42)))
end
assert(not pcall(resolve.resolve_width, nil))
assert(not pcall(resolve.resolve_height({ padding = "bad" }), nil, 10, 20))

local function picker(name, preview, border, config)
  local p = {
    original_win_id = api.nvim_get_current_win(), layout_strategy = name,
    window = { border = border, borderchars = { { "─", "│" }, prompt = { "╍", "║" } } },
    layout_config = config or {},
    prompt_title = "🔎", results_title = "Results", preview_title = "résumé",
  }
  if preview == "on" then p.previewer = {} elseif preview == "off" then p.previewer = false end
  return p
end

local function compare(p, cols, rows, override)
  local a, b = vim.deepcopy(p), vim.deepcopy(p)
  local name = p.layout_strategy
  local label = name .. " at " .. cols .. "x" .. rows
  local expected, actual
  if override then
    expected = reference[name](a, cols, rows, override)
    actual = strategies[name](b, cols, rows, override)
  else
    expected = old_window.get_window_options(a, cols, rows)
    actual = window.get_window_options(b, cols, rows)
  end
  eq(expected, actual, label)
  eq(a.__flex_strategy, b.__flex_strategy, label .. " flex branch")
  eq(a.layout_config, b.layout_config, label .. " config state")
  layouts = layouts + 1
end

vim.o.showtabline = 0
for name in pairs(reference._configurations) do
  for _, size in ipairs(sizes) do
    for _, preview in ipairs({ "on", "off", "nil" }) do
      for _, border in ipairs({ true, false }) do
        compare(picker(name, preview, border), size[1], size[2])
      end
    end
  end
end

-- Combined tabline, origin, position, mirroring, padding and title behavior.
vim.o.showtabline = 2
for _, name in ipairs({ "horizontal", "vertical", "center", "bottom_pane" }) do
  for _, pos in ipairs({ "top", "bottom" }) do
    for _, anchor in ipairs(anchors) do
      for _, mirror in ipairs({ false, true }) do
        for _, border in ipairs({ true, false, { true, prompt = false, preview = { 1, 0, 1, 0 } } }) do
          local settings = { mirror = mirror, prompt_position = pos, width = { padding = 3 },
            height = { padding = 0.1 }, preview_cutoff = 1, anchor = anchor, anchor_padding = 2 }
          if name == "vertical" then settings.preview_height = { 0.6, min = 11 }
          elseif name ~= "center" then settings.preview_width = { 0.4, max = 50 } end
          compare(picker(name, "on", border, settings), 153, 58)
        end
      end
    end
  end
end

-- Deterministic combinations include off-grid sizes, double-precision custom
-- functions, disabled previews and small grids where minimum spacing wins.
-- Do not change the process-wide math.random seed used by Telescope tests.
local seed = 324162
local function rand(n)
  seed = (seed * 48271) % 2147483647
  return seed % n + 1
end
local function pick(values) return values[rand(#values)] end
local function dimension()
  local fraction, fixed, raw = rand(10000) / 10001, rand(550), rand(700) / 7
  return pick({ 0, fraction, fixed, fixed + 0.1, { padding = rand(17) }, { padding = fraction },
    { fraction, min = 32 }, { fraction, max = 31 }, function() return raw end })
end
for _ = 1, 6000 do
  local name = pick({ "horizontal", "vertical", "center", "cursor", "bottom_pane", "current_buffer", "flex" })
  local cols, rows, c = rand(440), rand(160), {}
  if name ~= "current_buffer" then
    c.height, c.width = dimension(), dimension()
    c.prompt_position, c.preview_cutoff = pick({ "top", "bottom" }), rand(70)
    if name ~= "cursor" then c.mirror, c.anchor, c.anchor_padding = rand(2) == 1, pick(anchors), rand(5) end
    if name == "vertical" then c.preview_height = dimension()
    elseif name ~= "center" and name ~= "flex" then c.preview_width = dimension() end
  end
  vim.o.showtabline = pick({ 0, 1, 2 })
  local p = picker(name, pick({ "on", "on", "off", "nil" }), pick({ true, false, { false, prompt = true } }), c)
  compare(p, cols, rows)
end

-- A real second tab and split give non-zero window origins and a real winbar.
vim.o.showtabline = 1
vim.cmd("tabnew")
vim.cmd("botright vsplit")
vim.cmd("botright split")
vim.wo.winbar = "layout"
local text = {}
for i = 1, 70 do text[i] = ("x"):rep(120) end
api.nvim_buf_set_lines(0, 0, -1, false, text)
api.nvim_win_set_cursor(0, { 34, 76 })
vim.cmd("redraw")
for _, size in ipairs(sizes) do
  compare(picker("cursor", "on", true, { width = 50, height = 15, preview_width = 0.35 }), size[1], size[2])
  compare(picker("current_buffer", "on", false), size[1], size[2])
  compare(picker("center", "on", true, { height = 8 }), size[1], size[2])
end

-- Exercise bounds passed to callbacks, ordering, suppressed previews, and
-- numerical values which must not be normalized again after a callback.
for _, name in ipairs({ "horizontal", "vertical", "cursor", "bottom_pane", "center" }) do
  for _, cutoff in ipairs({ 1, 999 }) do
    for _, padded in ipairs({ false, true }) do
      local function run(impl)
        local seen = {}
        local function size(key, n)
          local function callback(self, cols, rows)
            assert(self.layout_strategy == name)
            seen[#seen + 1] = { key, cols, rows }
            return n
          end
          if padded then return { padding = callback } end
          return callback
        end
        local opts = { width = size("width", padded and 4.5 or 88.25),
          height = size("height", padded and 2.5 or 32.75), preview_cutoff = cutoff }
        if name == "vertical" then opts.preview_height = size("preview_height", 9.25)
        elseif name ~= "center" then opts.preview_width = size("preview_width", 28.25) end
        return { impl[name](picker(name, "on", true, opts), 157, 61), seen }
      end
      eq(run(reference), run(strategies), name .. " callback bounds")
      layouts = layouts + 1
    end
  end
end

for _, name in ipairs({ "horizontal", "cursor", "bottom_pane" }) do
  for _, width in ipairs({ 149, 150, 199, 200, 243 }) do
    compare(picker(name, "on", true, { width = width, preview_cutoff = 0 }), width, 55)
    compare(picker(name, "on", false, { width = width, preview_width = 0 }), width, 55)
  end
end
compare(picker("bottom_pane", "on", true, { height = function() return nil end }), 155, 75)
compare(picker("vertical", "on", true, { height = 30, preview_height = 0 }), 126, 79)
compare(picker("horizontal", "on", true, { horizontal = { width = 90, mirror = false } }),
  126, 79, { width = 50, mirror = true })
compare(picker("flex", "on", true, { flip_columns = 170, flip_lines = 18,
  flex = { vertical = { mirror = true, height = 25 } } }), 169, 40)
compare(picker("flex", "on", true, { flip_columns = 170, flip_lines = 18,
  flex = { horizontal = { mirror = true, height = 25 } } }), 170, 40)

for _, f in ipairs({ "get_ivy", "get_dropdown", "get_cursor" }) do
  for _, args in ipairs({ {}, { layout_config = { prompt_position = "bottom" } },
    { layout_config = { height = 17, width = 77 }, border = false, results_title = "Hi", winblend = 13 },
    { layout_config = { prompt_position = "top" }, borderchars = { preview = { "+" } } } }) do
    local function normalize(impl)
      local t = impl[f](vim.deepcopy(args))
      for _, key in ipairs({ "width", "height" }) do
        local get = t.layout_config[key]
        if type(get) == "function" then
          t.layout_config[key] = { get(nil, 150, 50), get(nil, 21, 6) }
        end
      end
      return t
    end
    eq(normalize(old_themes), normalize(themes), f)
  end
end

local function layout_types(Layout)
  local source, border = {}, {}
  local calls = {}
  local d = Layout(source)
  local w = Layout.Window({ border = border })
  assert(rawequal(source, d) and rawequal(w.border, border))
  d:mount(); d:unmount(); d:update(); w.border:change_title("foo")
  local extension = setmetatable({ mount = function() calls[#calls + 1] = "mount" end,
    update = function() end, unmount = function() end }, {})
  Layout(extension):mount()
  return { getmetatable(Layout).__name, getmetatable(Layout.Window).__name, calls }
end
eq(layout_types(oracle("telescope.pickers.layout")), layout_types(require("telescope.pickers.layout")), "layout types")

for _, case in ipairs({
  { "horizontal", { prompt_position = "left" }, "Unknown prompt_position" },
  { "center", { preview_width = 30 }, "Unsupported layout_config key" },
  { "vertical", { width = -4 }, "Invalid configuration option" },
  { "cursor", { mirror = false }, "Unsupported layout_config key" },
}) do
  for _, impl in ipairs({ reference, strategies }) do
    local ok, err = pcall(impl[case[1]], picker(case[1], "on", true, case[2]), 130, 60)
    assert(not ok and err:find(case[3], 1, true), tostring(err))
  end
end


local state = require("telescope.state")
local old_actions = oracle("telescope.actions.layout")
local layout_actions = require("telescope.actions.layout")
local action_count = 0
local function run_actions(impl, name, branch, initial, sequence)
  local p = picker(name, "on", true, vim.deepcopy(require("telescope.config").values.layout_config))
  local a, b = { which = "A" }, { which = "B" }
  p.prompt_bufnr, p.__flex_strategy = 777, branch
  p.previewer, p.all_previewers, p.current_previewer_index = b, { a, b }, 2
  p.layout_config.flex = { vertical = { mirror = true }, horizontal = { prompt_position = "top" } }
  p.__cycle_layout_list = {
    "vertical", { layout_strategy = "center", layout_config = { prompt_position = "top" }, previewer = false },
    { layout_strategy = "horizontal" }, { layout_strategy = "cursor", previewer = { which = "C" } },
  }
  local layout, changes = {}, 0
  if initial == "on" then layout.preview = { winid = 123 }
  elseif initial == "hidden" then p.previewer, p.hidden_previewer = nil, b
  elseif initial == "disabled" then p.previewer = false end
  function p:full_layout_update()
    changes = changes + 1
    layout.preview = self.previewer and { winid = 123 } or nil
  end
  state.set_status(p.prompt_bufnr, { picker = p, layout = layout })
  local snapshots = {}
  for _, action in ipairs(sequence) do
    impl[action](p.prompt_bufnr)
    if action == "toggle_preview" then
      assert((not p.previewer or rawequal(p.previewer, b)) and (not p.hidden_previewer or rawequal(p.hidden_previewer, b)))
    end
    snapshots[#snapshots + 1] = vim.deepcopy({
      name = p.layout_strategy, config = p.layout_config, index = p.__layout_index, visible = layout.preview,
      active = p.previewer, hidden = p.hidden_previewer, redraws = changes,
    })
  end
  state.clear_status(p.prompt_bufnr)
  return snapshots
end
local function check_actions(name, branch, initial, sequence)
  local expected = run_actions(old_actions, name, branch, initial, sequence)
  local actual = run_actions(layout_actions, name, branch, initial, sequence)
  for i, step in ipairs(sequence) do
    eq(expected[i], actual[i], name .. " " .. step)
    action_count = action_count + 1
  end
end
for name in pairs(reference._configurations) do
  for _, initial in ipairs({ "on", "disabled", "hidden", "below_cutoff" }) do
    local branch
    if name == "flex" then branch = initial == "on" and "horizontal" or "vertical" end
    check_actions(name, branch, initial, {
      "toggle_preview", "toggle_preview", "toggle_prompt_position", "toggle_prompt_position",
      "toggle_mirror", "toggle_mirror", "toggle_padding",
    })
  end
end
for _, direction in ipairs({ "cycle_layout_next", "cycle_layout_prev" }) do
  check_actions("vertical", nil, "on", { direction, direction, direction, direction, direction, direction,
    "cycle_layout_prev", "cycle_layout_next" })
end
assert(not pcall(function() return layout_actions.not_an_action end))


print('PASS '..checks..' ABI comparisons, '..layouts..' full layouts, '..action_count..' action transitions')
