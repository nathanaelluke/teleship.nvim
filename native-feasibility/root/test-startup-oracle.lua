-- Stock --clean startup in two independent processes. The original plugin
-- is only on the oracle's runtimepath; the native child gets no Plenary.
local function facts()
  local a, out = vim.api, {}
  local telescope = require("telescope")
  local function links()
    local summary = {}
    for name, group in pairs(a.nvim_get_hl(0, {})) do
      if vim.startswith(name, "Telescope") then
        summary[name] = group.link or group.fg or false
      end
    end
    return summary
  end
  out.command = vim.fn.exists(":Telescope")
  out.before = links()
  assert(out.command == 2 and vim.tbl_count(out.before) == 55)
  telescope.setup()
  out.after = links()
  local config = require("telescope.config")
  local function snapshot(v)
    if type(v) == "function" then return "<callback>" end
    if type(v) ~= "table" then return v end
    local t = {}
    for k, value in pairs(v) do t[k] = snapshot(value) end
    return t
  end
  out.defaults = snapshot(config.values)
  out.options = vim.fn.getcompletion("Telescope find_files ", "cmdline")
  table.sort(out.options)
  out.setup_help = telescope.__format_setup_keys()
  -- Confirm that a typo neither changes valid defaults nor becomes a silent
  -- success. Use a table exception to catch accidental string conversions.
  for _ = 1, 100 do
    local ok, err = pcall(telescope.setup, {default={}, defaults={layout_strategy="center"}})
    assert(not ok and tostring(err):find("'default' is not a valid value for setup. See 'defaults'", 1, true))
  end
  assert(config.values.layout_strategy == "horizontal")
  local sentinel = {}
  local ok, err = pcall(telescope.setup, setmetatable({}, {__index = function(_, k)
    if k == "default" then error(sentinel) end
  end}))
  assert(not ok and err == sentinel)
  for _, bad in ipairs({false, true, 10, function()end}) do
    assert(not pcall(telescope.setup, {defaults=bad}))
    assert(not pcall(telescope.setup, {pickers=bad}))
  end
  assert(not pcall(telescope.setup, {pickers="bad"}))
  -- Preserve public setter wrapping and inherited configuration tables.
  local calls, original = {}, {}
  for _, setter in ipairs({"set_defaults", "set_pickers"}) do
    original[setter] = config[setter]
    config[setter] = function(value)
      calls[#calls+1] = setter
      return original[setter](value)
    end
  end
  telescope.setup(setmetatable({}, {__index={
    defaults={scroll_strategy="limit", nonstock_default=true},
    pickers={buffers={show_all_buffers=true}},
  }}))
  assert(config.values.scroll_strategy=="limit" and config.values.nonstock_default==nil)
  assert(config.pickers.buffers.show_all_buffers)
  assert(table.concat(calls, ",") == "set_defaults,set_pickers")
  for key, fn in pairs(original) do config[key] = fn end
  vim.cmd.colorscheme("default")
  out.reset = links()
  a.nvim_set_hl(0, "TelescopeSelection", {fg=0x123456})
  a.nvim_create_user_command("Telescope", function() end, {force=true})
  telescope.setup({})
  package.loaded.telescope = nil
  require("telescope")
  out.custom = links()
  assert(out.custom.TelescopeSelection == 0x123456)
  assert(a.nvim_get_commands({builtin=false}).Telescope.nargs == "0")
  vim.fn.writefile({vim.json.encode(out)}, vim.env.SHIP_STARTUP_OUTPUT)
end

if vim.env.SHIP_STARTUP_CHILD == "yes" then
  facts()
  return
end

local script = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
local function child(runtime, upstream)
  local path = vim.fn.tempname()
  local result = vim.system({
    vim.v.progpath, "--headless", "--clean", "-i", "NONE", "-n",
    "--cmd", "lua if vim.env.SHIP_STARTUP_REF == 'yes' then vim.opt.rtp:prepend(vim.env.PLENARY_DIR) end; vim.opt.rtp:prepend(vim.env.SHIP_STARTUP_RTP)",
    "-c", "lua local ok,e=pcall(dofile,vim.env.SHIP_STARTUP_SCRIPT); if not ok then print(e); vim.cmd('cquit') end", "-c", "qa!",
  }, {text=true, env={
    SHIP_STARTUP_OUTPUT=path, SHIP_STARTUP_RTP=runtime, SHIP_STARTUP_SCRIPT=script,
    SHIP_STARTUP_CHILD="yes", SHIP_STARTUP_REF=upstream and "yes" or "no",
  }}):wait(12000)
  assert(result.code == 0, result.stderr .. result.stdout)
  local value = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
  vim.fn.delete(path)
  return value
end
local native = child(assert(vim.env.TELESCOPE_TEST_RTP), false)
local original = child(assert(vim.env.UPSTREAM_DIR), true)
for key, value in pairs(original) do
  assert(vim.deep_equal(native[key], value), "Telescope startup mismatch: " .. key)
end
print("PASS: clean startup, 55 highlight links, colorscheme and custom overrides, exact defaults, completion, setup errors and " .. #original.setup_help .. " help bytes")
