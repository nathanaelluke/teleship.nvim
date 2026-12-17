-- Compare factory shape, alias identity, callback methods and constructor
-- errors in separate stock and native Neovim processes. Invoked by
-- picker-oracle.sh, never loaded by the runtime.
local mode, filename = arg[1], arg[2]
local env = vim.env
if not mode then
  local function collect(side)
    local record = vim.fn.tempname()
    local proc = vim.system({ vim.v.progpath, "--headless", "-n", "-i", "NONE", "-u", "NONE", "--noplugin",
      "-l", assert(env.PREVIEW_SUITE) .. "/factory-oracle.lua", side, record },
      { text = true, timeout = 15000 }):wait()
    assert(proc.code == 0 and proc.signal == 0, side .. ": " .. proc.stdout .. proc.stderr)
    local actual = vim.fn.readfile(record)
    vim.fn.delete(record)
    return actual
  end
  local expected, actual = collect("upstream"), collect("native")
  assert(#expected > 700 and #expected == #actual, "factory observation count differs")
  for i = 1, #expected do
    assert(expected[i] == actual[i], "factory mismatch: " .. expected[i] .. " vs " .. actual[i])
  end
  print(("PASS: %d isolated upstream previewer factory observations"):format(#expected))
  return
end

if mode == "upstream" then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd.runtime("plugin/telescope.lua")
else
  vim.opt.rtp:prepend(assert(env.PREVIEW_RUNTIME))
  if env.PREVIEW_DEV then vim.opt.rtp:prepend(env.PREVIEW_DEV) end
end
local B = require("telescope.previewers.buffer_previewer")
local T = require("telescope.previewers.term_previewer")
local P = require("telescope.previewers")
if mode == "native" then assert(debug.getinfo(P.new, "S").what == "C") end
local out = {}
local function rec(key, value)
  out[#out + 1] = key .. "=" .. tostring(value)
end
local function sample(key, fn, ...)
  local ok, value = pcall(fn, ...)
  if ok then
    rec(key, type(value) == "string" and value or type(value))
  else
    local message = tostring(value):match("([^\n]*)"):gsub(".-/telescope/(.*%.lua:%d+): ", "")
    rec(key, "ERROR " .. message)
  end
end
for group, module in pairs({ P = P, B = B, T = T }) do
  for key, factory in pairs(module) do
    local id = group .. "." .. key
    if type(factory) == "table" and key ~= "Previewer" then
      rec(id .. ".raw", type(rawget(factory, "__call")))
      rec(id .. ".mt", type(getmetatable(factory)))
      sample(id .. ".called", factory, {})
      if rawget(factory, "__call") then sample(id .. ".call", factory.__call) end
      sample(id .. ".nilopts", factory.new)
      local previewer = assert(factory.new({}))
      local entry = { value = "abc.txt", filename = "abc.txt", path = vim.uv.cwd() .. "/abc.txt", lnum = 2 }
      for _, field in ipairs({ "_setup_func", "_teardown_func", "_scroll_fn", "_scroll_horizontal_fn",
        "_send_input", "_title_fn", "_dyn_title_fn" }) do
        rec(id .. "." .. field, type(previewer[field]))
      end
      sample(id .. ".static", previewer.title, previewer, nil, false)
      sample(id .. ".dyn", previewer.title, previewer, entry, true)
      sample(id .. ".nil", previewer.title, previewer, nil, true)
      if previewer._title_fn then sample(id .. ".f", previewer._title_fn, previewer) end
      if previewer._dyn_title_fn then sample(id .. ".d", previewer._dyn_title_fn, previewer, entry) end
      if previewer._setup_func then sample(id .. ".setup", previewer._setup_func, previewer, {}) end
      previewer:teardown()
    elseif type(factory) == "function" then
      rec(id, "export")
    end
  end
end
for key, factory in pairs(B) do
  if type(factory) == "table" then
    local name = T[key] and "vim_buffer_" .. key or key
    rec("buffer." .. key .. ".same", factory == P[name])
  end
end
for key, factory in pairs(T) do
  if type(factory) == "table" then rec("term." .. key .. ".same", factory == P[key]) end
end
rec("B.maker", P.buffer_previewer_maker == B.file_maker)
rec("B.qflist", B.qflist == B.vimgrep)
rec("T.qflist", T.qflist == T.vimgrep)
rec("B.constructor", P.new_buffer_previewer == B.new_buffer_previewer)
rec("T.constructor", P.new_termopen_previewer == T.new_termopen_previewer)
table.sort(out)
vim.fn.writefile(out, filename)
