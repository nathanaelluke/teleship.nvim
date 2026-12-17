-- A basic host fixture: config and builtin callbacks are owned by the test,
-- not by the native command module. No plugin code in the runtime path.
local reg = require("telescope._extensions")
local command = require("telescope.command")
assert(debug.getinfo(reg.load).what=="C" and debug.getinfo(command.convert_user_opts).what=="C")
local integrated = vim.env.NATIVE_COMBINED == "1"
local telescope
if integrated then
  telescope = require("telescope")
  telescope.setup({extensions={sample={option=42}}})
  -- Extension-specific command keys are registered after setup; names
  -- outside the stock schema are not general Telescope default options.
  local values = require("telescope.config").values
  values.numeric_test, values.string_test, values.flag_test = 4, "", true
  values.limit, values.default_text = 70, ""
  assert(telescope.load_extension~=reg.load and telescope.register_extension~=reg.register and telescope.extensions==reg.manager)
  for _,key in ipairs({"load", "register"}) do
    local old, mark = reg[key], {}
    reg[key] = function(...)
      assert(select("#",...)==1)
      return ..., nil, mark
    end
    local call = telescope[key.."_extension"]
    local arg = {}
    local a,b,c = call(arg,"ignored")
    assert(a==arg and b==nil and c==mark)
    assert(select("#",call())==3)
    reg[key] = function() error(mark) end
    local ok,err = pcall(call,arg)
    assert(not ok and err==mark)
    reg[key]=old
  end
  assert(telescope.register_extension(false)==false and telescope.register_extension()==nil)
else
  telescope = { extensions = reg.manager, load_extension = reg.load, register_extension = reg.register }
package.loaded["telescope"] = telescope
package.loaded["telescope.builtin"] = {}
package.loaded["telescope.config"] = { values = {
    numeric_test=4, string_test="", flag_test=true, layout_config={}, preview={}, path_display={},
    layout_strategy="horizontal", default_text="", limit=70, border=true,
} }
end
-- The pinned parser requires telescope.utils only for an untested warning branch.
if not integrated then package.loaded["telescope.utils"] = { notify = function() error("unexpected notify") end } end
local real_theme = vim.env.NATIVE_THEMES
if real_theme then
  vim.opt.runtimepath:append(real_theme)
elseif not integrated then
  package.loaded["telescope.themes"] = {get_dropdown=function(opts)
    opts.theme, opts.layout_strategy, opts.sorting_strategy = "dropdown", "center", "ascending"
    return opts
  end}
end
do
-- Load only the pinned command parser as a differential oracle. Its imports
-- resolve to the standalone bindings; no upstream plugin or Plenary in rtp.
local upstream = assert(vim.env.UPSTREAM_DIR, "set UPSTREAM_DIR")
assert(not vim.tbl_contains(vim.opt.runtimepath:get(), upstream))


local port = require("telescope.command")
local oracle = assert(loadfile(upstream .. "/lua/telescope/command.lua"))()
local function equal(a, b, desc)
  assert(vim.deep_equal(a, b), desc .. ": " .. vim.inspect(a) .. " != " .. vim.inspect(b))
end
local checks = 0
local function compare(key, value)
  local native, pinned = { [key] = value }, { [key] = value }
  port.convert_user_opts(native)
  oracle.convert_user_opts(pinned)
  equal(native, pinned, key .. "=" .. value)
  checks = checks + 1
end
port.register_keyword("extras")
oracle.register_keyword("extras")
for _, key in ipairs({
  "symbols", "ignore_symbols", "find_command", "vimgrep_arguments", "sections",
  "search_dirs", "extras", "layout_config", "numeric_test", "string_test", "flag_test", "untyped",
}) do
  for _, value in ipairs({
    "", '"', '""', "''", "' '", "nil", "null", "false", "true", "v:true", "v:false", "v:null",
    " 2 ", "0", "1", "-42", "01", "010", "00109", "0000000077", "-.5", "+.5", "0.5",
    "-0.", "1.", "1.25e-3", "1E3", "0xff", "0b0101", "0o17", "-0o7", "-0b101", "abc",
    ",", ",,", ",a,", "a,,b", "x, y", "false,true", "1,2,3", "rg,--files,--glob=*.lua",
    '"foo,bar"', "'it''s done'", [=[["a", "b"]]=], [=[["a,b", "\t", "\x41", "\u03bb"]]=],
    [=[{'a','b'}]=], [=[{width = 0.5, height = 42}]=], [=[#{a: v:true, b: [1, 2, 3]}]=],
    "[]", "{}", "[1,2,]", "[1;2]", "[", "{", "{'width': 0.5}", "a/b", "left=right", "☀",
  }) do compare(key, value) end
end
-- The same spelling has different semantics in a Vim list/dictionary
-- and a Lua table. Feed only constant data to the original parser.
for _, literal in ipairs({
  "[010, -012, 0o17, -0o17]", "#{a: 0o17, b: [010, -010]}",
  "{'title': 'it''s', 'x': 010}", "{x=010, y=-012, z=1e3}",
  [=[{x='a\nb', y="\123", z="\17"}]=], [=[{['\x41']='foo'}]=],
  [=[['a\nb', "\123", "\17"]]=], [=[{"\123", "\017", 'it\'s'}]=],
}) do
  compare("layout_config", literal)
  compare("symbols", literal)
end
-- Plain Lua tables and Vim dictionaries can be deep-equal but differ
-- in RPC/JSON representation. Compare the empty-container type as well.
for _, literal in ipairs({"{}", "[]", "#{ }", "{'x': {}}", "#{x: {}, a: []}", "['a', {}, []]", "{{}}", "{x={}}"}) do
  for _, key in ipairs({"sections", "ignore_symbols", "symbols", "path_display", "layout_config", "find_command", "search_dirs", "preview"}) do
    local a, b = {[key]=literal}, {[key]=literal}
    port.convert_user_opts(a)
    oracle.convert_user_opts(b)
    equal(vim.inspect(a), vim.inspect(b), key.."="..literal)
    checks = checks + 1
  end
end
-- Compare dispatch (not just parsing) with the same live builtin and extension callbacks.
local ran
local function callback(label)
  return function(opts)
    ran = { label, opts }
    return ran
  end
end
local builtins = require("telescope.builtin")
builtins.probe, builtins.builtin = callback("probe"), callback("builtin")
package.preload["telescope._extensions.probe-extra"] = function()
  return telescope.register_extension({
    exports = { ["probe-extra"] = callback("exact"), ["other-name"] = callback("alias") },
  })
end
for _, args in ipairs({
  {}, { "probe" }, { "probe", "a=1", "a=2", "b=", 'c=""', "d=a=b", "symbols=,a,b," },
  { "probe", [[default_text=one | two]], [[cwd=a b]], "extras=rg,-F,--x=3", "previewer=false" },
  { "probe", "layout_config={width=0.9,height=22}", "symbols=['abc','def']" },
  { "probe", 'default_text="', '"' }, { "probe-extra", "x=2" },
  { "probe-extra", "other-name", "value=2", "sections=1,2,3," },
}) do
  ran = nil
  oracle.load_command(unpack(args))
  local expected = assert(ran)
  ran = nil
  port.load_command(unpack(args))
  equal(assert(ran), expected, vim.inspect(args))
  checks = checks + 1
end

-- Deliberate differences. The reference evaluates Vimscript and Lua for
-- table values. Here only harmless constants go through that evaluator.
local arithmetic, direct = { layout_config = "1 + 2" }, { layout_config = "1 + 2" }
oracle.convert_user_opts(arithmetic)
port.convert_user_opts(direct)
assert(arithmetic.layout_config == 3 and direct.layout_config == nil)
local disabled, respected = { preview = "false" }, { preview = "false" }
oracle.convert_user_opts(disabled)
port.convert_user_opts(respected)
assert(disabled.preview == nil and respected.preview == false)
-- Never send actual code to the oracle. The port treats it as invalid data.
local unsafe = { layout_config = "(function() vim.g.invalid_eval = true; return {} end)()" }
port.convert_user_opts(unsafe)
assert(unsafe.layout_config == nil and vim.g.invalid_eval == nil)
print(("PASS: %d pinned command-parser/dispatch comparisons; no expression evaluation, explicit preview=false retained"):format(checks))

end
-- Standalone regression coverage. No upstream runtime or Plenary required.
local a = vim.api
local function eq(actual, expected)
  assert(vim.deep_equal(actual, expected), vim.inspect(actual) .. " ~= " .. vim.inspect(expected))
end
local function completion(line)
  return vim.fn.getcompletion(line, "cmdline")
end


local hooks=debug.getregistry()["telescope.nvim:command"]
assert(type(hooks)=="table" and command.complete==nil and command.load_user_command==nil)
if not integrated then
  a.nvim_create_user_command("Telescope", hooks.dispatch, {nargs="*",complete=hooks.complete})
  reg.set_config({sample={option=42}})
end
local config = require("telescope.config")
local registry = require("telescope._extensions")
local builtin = require("telescope.builtin")
local seen, calls = nil, 0
local function capture(opts)
  seen = opts
  return opts
end
local original = builtin.builtin
builtin.builtin, builtin.probe = capture, capture


local load_cmd, args = command.load_command
command.load_command=function(...) args={...} end
vim.cmd([[Telescope test file=a\ b z=]])
eq(args,{"test","file=a b","z="})
vim.cmd("Telescope")
eq(args,{})
command.load_command=load_cmd
command.register_keyword("custom")
vim.cmd("Telescope")
eq(seen, {})
vim.cmd([[Telescope probe default_text=left=right hidden=true border=false limit=21 custom=x,,z find_command=rg,--files,--glob=*.lua theme=dropdown]])
eq(seen.default_text, "left=right")
eq(seen.hidden, true)
eq(seen.border, false)
eq(seen.limit, 21)
eq(seen.custom, { "x", "", "z" })
eq(seen.find_command, { "rg", "--files", "--glob=*.lua" })
eq(seen.layout_strategy, "center")
eq(seen.sorting_strategy, "ascending")
assert(select("#",command.load_command("probe", "default_text=space ! | =☀", "hidden=false"))==0)
eq(seen, { default_text = "space ! | =☀", hidden = false })
assert(not pcall(command.load_command, "probe", "theme=missing"))

-- The native command owns whitespace escaping. Ship also accepts quoted
-- strings/literals with spaces, but never evaluates an Ex suffix.
vim.cmd([[let g:before_telescope = 7 | Telescope probe default_text=foo\ bar b= c="" d='' dirs=, symbols=,,]])
eq(vim.g.before_telescope, 7)
eq(seen, { default_text = "foo bar", b = "", c = "", d = "", dirs = ",", symbols = { "", "", "" } })
vim.cmd([[Telescope probe layout_config={ title = 'it\'s ready', x = 012 } hidden=true]])
eq(seen, {layout_config={title="it's ready",x=12},hidden=true})
vim.cmd([[Telescope probe default_text="foo    | bar = yes" hidden=true layout_config={ width = 0.5, prompt_position = 'top' }]])
eq(seen, { default_text = "foo    | bar = yes", hidden = true, layout_config = { width = .5, prompt_position = "top" } })
vim.cmd([[Telescope probe default_text='it''s a | b' search_dirs=['foo bar', 'one,two'] theme="dropdown"]])
eq(seen.default_text, "it's a | b")
eq(seen.search_dirs, { "foo bar", "one,two" })
eq(seen.theme, "dropdown")
vim.cmd([[Telescope probe default_text=a\|b other=a|b " do not treat this as an extension command]])
eq(seen, { default_text = [[a\|b]], other = "a|b" })
vim.cmd([[Telescope probe default_text="\x41\102\u03bb\U0001f603" literal="false" limit=0b101]])
eq(seen, { default_text = "ABλ😃", literal = "false", limit = 5 })
vim.cmd([[Telescope probe symbols= a= str='a  b' find_command=,rg,,--files,]])
eq(seen, { symbols = { "" }, a = "", str = "a  b", find_command = { "", "rg", "", "--files", "" } })
a.nvim_cmd({ cmd = "Telescope", args = { "probe", "default_text=raw | text  with spaces", "border=false" } }, {})
eq(seen, { default_text = "raw | text  with spaces", border = false })
local notify, warning = vim.notify, nil
vim.notify = function(message) warning = message end
seen = nil
vim.cmd([[Telescope probe hidden=true | let g:command_injection = 1]])
assert(not seen and not vim.g.command_injection and warning:find("trailing Ex commands", 1, true))
local level, information
vim.notify = function(message, severity, opts) warning, level, information = message, severity, opts end
vim.cmd("Telescope deliberately_missing_picker")
eq(warning, "[telescope.run_command]: Unknown command")
eq(level, vim.log.levels.ERROR)
eq(information, {title="telescope.nvim"})
vim.notify = notify

local opts = {
  layout_config = [=[#{v: v:true, x: [v:null, v:false, "hello\nworld"], key: {'v': 0xff, 'q': 'it''s'}}]=],
  path_display = [=[{ "shorten", x = { 12, -1.25e2, ["a:b"] = false, [5] = 6; }, }]=],
  search_dirs = [=[["src/a", "src/b", "a,b"]]=],
  symbols = [=[{'ABC', 'a', 'b', v:true}]=],
  preview = "false",
  limit = "not-a-number",
  fold = "1.5e-2",
  keep = { 1, false },
}
command.convert_user_opts(opts)
eq(opts, {
  layout_config = { v = true, x = { vim.NIL, false, "hello\nworld" }, key = { v = 255, q = "it's" } },
  path_display = { "shorten", x = { 12, -125, ["a:b"] = false, [5] = 6 } },
  search_dirs = { "src/a", "src/b", "a,b" },
  symbols = { "ABC", "a", "b", true },
  preview = false, fold = 0.015, keep = { 1, false },
})
for _, value in ipairs({
  "(function() vim.g.untrusted = 1; return {} end)()",
  "execute('let g:untrusted = 1')",
  ("{"):rep(70) .. ("}"):rep(70), "{", "[1,2", "{'broken':}", "{a=1 b=2}",
}) do
  opts = { layout_config = value }
  command.convert_user_opts(opts)
  assert(opts.layout_config == nil and vim.g.untrusted == nil)
end
local sample = { sample = capture, select = capture, preview = capture }
local function health() end
package.preload["telescope._extensions.sample"] = function()
  return telescope.register_extension({
    exports = sample, health = health,
    setup = function(ext, flat)
      eq(ext, { option = 42 })
      assert(flat == config.values and flat.limit == 70)
      assert(telescope.extensions.sample == sample)
      calls = calls + 1
    end,
  })
end
assert(not rawget(telescope.extensions, "sample"))
vim.cmd("Telescope sample select hidden=true")
eq(seen, { hidden = true })
assert(telescope.load_extension("sample") == sample and telescope.extensions.sample == sample)
assert(calls == 2 and registry._health.sample == health)
vim.cmd("Telescope sample default_text=direct")
eq(seen, { default_text = "direct" })
eq(completion("Telescope sam"), { "sample" })
eq(completion("Telescope sample s"), { "sample", "select" })
eq(completion("Telescope sample select layout_"), { "layout_config", "layout_strategy" })
eq(completion("Telescope prob"), { "probe", "probe-extra" })
eq(hooks.complete("sel", "silent :Telescope  sample   sel suffix", #"silent :Telescope  sample   sel"), { "select" })

local attempts = 0
package.preload["telescope._extensions.retry"] = function()
  return telescope.register_extension({
    exports = sample, setup = function()
      attempts = attempts + 1
      if attempts == 1 then error("temporarily unavailable") end
    end,
  })
end
assert(not pcall(telescope.load_extension, "retry"))
assert(rawget(telescope.extensions, "retry") == nil)
assert(telescope.load_extension("retry") == sample and attempts == 3)
for _, name in ipairs({ "..", "../x", ".foo", "bar.", "a..b", "", "missing_extension_xyz" }) do
  assert(not pcall(telescope.load_extension, name))
end
-- Lazy, cached, hyphenated, dotted and directory modules all use the
-- normal loader; aliases apply only to the extension's default export.
package.preload["telescope._extensions.alpha-beta"] = function()
  return telescope.register_extension({ exports = { alpha_beta = capture, ["open-one"] = capture } })
end
package.loaded["telescope._extensions.nested.alpha"] = { exports = { open = capture } }
vim.cmd("Telescope alpha-beta key=alias")
eq(seen.key, "alias")
vim.cmd("Telescope alpha-beta open-one key=subcommand")
eq(seen.key, "subcommand")
vim.cmd("Telescope nested.alpha open key=dotted")
eq(seen.key, "dotted")
eq(completion("Telescope alpha-beta open"), { "open-one" })
package.loaded["telescope._extensions.exact-name"] = {
  exports = { ["exact-name"] = capture, exact_name = function() error("alias shadowed exact name") end },
}
vim.cmd("Telescope exact-name key=exact")
eq(seen.key, "exact")
local runtime = vim.fn.tempname()
local directory = runtime .. "/lua/telescope/_extensions"
vim.fn.mkdir(directory .. "/lazy_dir", "p")
local registration = { [[return require("telescope").register_extension({ exports = { open = function() vim.g.fixture_lazy_calls=(vim.g.fixture_lazy_calls or 0)+1; return 42 end } })]] }
assert(vim.fn.writefile(registration, directory .. "/lazy_dir/init.lua") == 0)
assert(vim.fn.writefile(registration, directory .. "/lazy_file.lua") == 0)
vim.opt.runtimepath:prepend(runtime)
assert(select("#",command.load_command("lazy_file", "open"))==0)
assert(select("#",command.load_command("lazy_dir", "open"))==0)
assert(vim.g.fixture_lazy_calls==2)
vim.opt.runtimepath:remove(runtime)
vim.fn.delete(runtime, "rf")
package.preload["telescope._extensions.broken_dependency"] = function()
  return require("telescope_test_missing_dependency")
end
local ok, problem = pcall(telescope.load_extension, "broken_dependency")
assert(not ok and problem:find("Error loading", 1, true) and problem:find("telescope_test_missing_dependency", 1, true))
package.preload["telescope._extensions.broken_dependency"] = function() return { exports = sample } end
assert(telescope.load_extension("broken_dependency") == sample)
local missing, reason = pcall(telescope.load_extension, "missing_extension_xyz")
assert(not missing and reason:find("isn't installed", 1, true))
builtin.builtin = original


local id = {}
package.preload["telescope._extensions.stress"] = function()
  return telescope.register_extension({exports={},setup=function() error(id) end})
end
builtin.faulty = function() error(id) end
for i=1,1000 do
  local ok, err = pcall(telescope.load_extension, "stress")
  assert(not ok and err == id and not rawget(reg.manager,"stress"))
  ok, err = pcall(command.load_command, "faulty")
  assert(not ok and err == id)
end
assert(select("#",command.load_command("probe","n=23"))==0 and seen.n==23)
print("PASS: native command, callbacks, literals, aliases, extension loading, rollback and 2000 exceptions")
