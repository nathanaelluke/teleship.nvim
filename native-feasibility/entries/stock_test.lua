-- Execute in two separate processes. The native process has no reference
-- Telescope, Plenary or Lua plugin on runtimepath, even for helper lookups.
local out=assert(vim.env.ENTRY_TEST_OUT)
local native=vim.env.ENTRY_RUNTIME
if native then
  vim.opt.rtp:prepend(native)
else
  vim.opt.rtp:prepend((vim.env.PLENARY_DIR or vim.fn.getcwd() .. '/plenary'))
  vim.opt.rtp:prepend((vim.env.UPSTREAM_DIR or vim.fn.getcwd() .. '/upstream'))
end
if vim.env.ENTRY_ICONS then vim.opt.rtp:prepend(vim.env.ENTRY_ICONS) end
local m = assert(require('telescope.make_entry'))

local state
if native then
  state={}
  package.loaded['telescope.state']=state
else state=require 'telescope.state' end
state.get_status = function()
  return { layout = { results = { winid = vim.api.nvim_get_current_win() } }, picker = { selection_caret = '> ' } }
end
local oracle=out..'/stock.mpack'
local checks={}
if native then
  local f=assert(io.open(oracle,'rb'))
  checks=vim.mpack.decode(f:read('*a'))
  f:close()
end
local count=0
local function record(value,why)
  count=count+1
  local text=vim.inspect(value,{newline='',indent=''})
  if native then
    assert(checks[count]==text, ('#%d %s: \ngot %s\nref %s'):format(count,why,text,tostring(checks[count])))
  else checks[count]=text end
end
local cwd=out..'/files'
vim.fn.mkdir(cwd..'/folder','p')
vim.fn.writefile({'one','two'},cwd..'/space file.lua')
vim.fn.writefile({'three'},cwd..'/folder/test.lua')
vim.api.nvim_buf_set_name(0,cwd..'/sample.lua')
vim.env.ENTRY_FIXTURE_PATH=cwd

local function compare(kind,opts,values,keys)
  local make=assert(m['gen_from_'..kind],kind)(opts)
  for _,value in ipairs(values) do
    local entry=make(value)
    local label=kind..' '..vim.inspect(value)
    record(entry==nil,label..' filtered')
    if entry then
      if kind=="treesitter" then assert(rawequal(entry.value,value.node)) end
      if kind=="lsp_symbols" or kind=="diagnostics" or kind=="commands" then assert(rawequal(entry.value,value)) end
      if kind=="autocommands" then assert(rawequal(entry.value.callback,value.callback)) end
      local fields={}
      for key in keys:gmatch('%S+') do fields[key]=entry[key] end
      record(fields,label..' fields')
      if type(entry.display)=='function' then
        record({entry:display()},label..' display')
        record({entry:display()},label..' repeated display')
      else record(entry.display,label..' label') end
    end
  end
end
compare("git_commits", { current_file = "f" }, {
  "", "1234567890 abc: def", "abcdef", "abcdef ", " abcd enough", "thing   more", " a: 0   ", "α😀 新",
}, "value msg ordinal current_file")
for _, show in ipairs({ false, true }) do
  compare("git_stash", { show_branch = show }, {
    "", "stash@{0}: WIP on main: abcd a new feature: two",
    "stash@{20}: On test/hi: bugfix", "stash@{4}: On name with spaces: spaces", "stash@{3}: On release: ",
  }, "value branch_name ordinal commit_info")
  compare("git_status", { cwd = cwd, git_icons = show and { added = "💡", deleted = "X" } or nil }, {
    "", "onefile", "?? q", "A  some file", " D src/old.txt", "MM sub/é", "AU conflict",
    "R  rename to", "CC copy", "!! ignore", "?? 🌟 .txt",
  }, "value status ordinal path")
end

local b = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_name(b, cwd .. "/sample.lua")
vim.api.nvim_buf_set_lines(b, 0, -1, false, { "local x = 1", "   print(x)  ", "return x" })
local tree = vim.treesitter.get_parser(b, "lua"):parse()[1]
local node = tree:root():named_child(0)
for _, show in ipairs({ true, false }) do
  compare("buffer", { cwd = cwd, bufnr_width = 3, disable_devicons = true, disable_coordinates = show }, {
    { bufnr = b, flag = "%", info = { hidden = 0, changed = 1, name = cwd .. "/sample.lua", lnum = 8 } },
    { bufnr = b, flag = "#", info = { hidden = 1, changed = 0, name = "", lnum = 0 } },
    { bufnr = b, flag = " ", info = { hidden = 1, changed = 1, name = "", lnum = -5 } },
  }, "value bufnr ordinal path filename lnum indicator")
  compare("treesitter", { bufnr = b, show_line = show }, {
    { node = node, kind = "var" }, { node = tree:root(), kind = "function" },
  }, "value ordinal kind node_text filename lnum col text start finish")
  for _, path_display in ipairs({ { "tail" }, { "hidden" } }) do
    compare("lsp_symbols", { path_display = path_display, show_line = show, bufnr = b }, {
      { text = "[Class] Main", filename = cwd .. "/sample.lua", lnum = 2, col = 3 },
      { text = "prefix [Function]  中文😀", bufnr = b, lnum = 1, col = 0, start = 5, finish = 10 },
      { text = "[Unknown] [nested]  name", bufnr = b, lnum = 5, col = 2 },
    }, "value ordinal filename lnum col symbol_name symbol_type start finish")
    for _, only in ipairs({ true, false }) do
      compare("ctags", { cwd = cwd, only_current_file = only, only_sort_tags = only,
          show_line = show, path_display = path_display, bufnr = b, show_kind = not only }, {
        "", "!_TAG_FILE_FORMAT\t2", 'test\tsample.lua\t/^local x = 1$/;"\tkind:variable\tline:1',
        'tag\tlib/module.c\t/^\tclass A$/;"\tkind:class', "haskell\tFoo.hs\t12",
        'other\tfile.txt\t/^test$/;"\tf', 'var\tsample.lua\t1',
      }, "ordinal tag filename lnum col kind scode path")
    end
  end
end
compare("packages", { column_len = 12 }, { "foo", "a.really.long.package.name", "" }, "valid value ordinal")
for _, sections in ipairs({ { "ALL" }, { "1", "3p" }, { "7" } }) do
  compare("apropos", { sections = sections }, {
    "echo (1) - print arguments", "printf, Printf (3p)  -   format: values",
    "ls(1) (Linux) - list directory", "a, b (7) - x-y-z", "weird-thing  (1)   -   ",
  }, "value section description ordinal keyword")
end
compare("marks", {}, { { line = "1 abc", filename = "foo", lnum = 2, col = 3 } }, "value ordinal lnum col start filename")
vim.fn.setreg("a", "multi-line\nregister\n")
vim.fn.setreg("b", "other")
compare("registers", {}, { "a", "b", "z" }, "value ordinal content")
compare("keymaps", { width_lhs = 8 }, {
  { mode = "n", lhs = " ab\t", noremap = 1, buffer = 0, rhs = "multi\nsecond" },
  { mode = "i", lhs = string.char(6), noremap = 0, buffer = 1, desc = "moves\nforward" },
  { mode = "t", lhs = "FOO", noremap = 1, buffer = 0, callback = function() end },
}, "value ordinal mode lhs desc valid")
compare("highlights", {}, { "Error", "Directory", "Custom" }, "value ordinal")
compare("picker", {}, { { prompt_title = "Buffers", default_text = "test" }, { prompt_title = "Commands" } },
  "value text ordinal")
for _, skip in ipairs({ true, false }) do
  compare("buffer_lines", {
      skip_empty_lines = skip, lnum_highlight_group = "Normal",
      line_highlights = { [2] = { [0] = "Function", [5] = "Text" } },
    }, {
      { lnum = 1, filename = "file", text = "" }, { lnum = 2, filename = "file", text = "hello there" },
      { lnum = 3, filename = "file", text = " " },
    }, "value filename ordinal lnum text")
end
compare("vimoptions", {}, {
  { name = "ambiwidth", value = "double", type = "string", scope = "global" },
  { name = "expandtab", value = false, type = "boolean", scope = "buf" },
  { name = "tabstop", value = 8, type = "number", scope = "buf" },
  { name = "fillchars", value = "a b\t", type = "string", scope = "global" },
}, "value ordinal")
for _, no_sign in ipairs({ true, false }) do
  for _, hide in ipairs({ true, false }) do
    for _, disable in ipairs({ true, false }) do
      compare("diagnostics", {
        no_sign = no_sign, path_display = { hide and "hidden" or "tail" },
        disable_coordinates = disable, line_width = disable and "full" or 0.5,
      }, {
        { filename = "lib/foo.lua", lnum = 5, col = 4, text = "syntax error", type = "ERROR" },
        { filename = "foo.lua", lnum = 15000, col = 121, text = "unused variable", type = "WARN" },
        { filename = "dir/main.lua", lnum = 5, col = 2, text = "prefer idiomatic style", type = "INFO" },
        { filename = "dir/main.lua", lnum = 42, col = 0, text = "hint", type = "HINT" },
      }, "value ordinal filename type lnum col text qf_type")
    end
  end
end
do
  local previous=vim.diagnostic.config()
  vim.diagnostic.config({signs={text={[1]='✖',[2]='⚑',[3]='hi',[4]=''}}})
  local examples={}
  for i,severity in ipairs({'ERROR','WARN','INFO','HINT'}) do
    examples[i]={filename='src/demo.lua',lnum=i,col=i+1,text='problem',type=severity}
  end
  compare('diagnostics',{path_display={'tail'}},examples,'type qf_type')
  for i,severity in ipairs({'E','W','I','N'}) do examples[i].type=severity end
  compare('diagnostics',{no_sign=true,path_display={'hidden'}},examples,'type qf_type')
  vim.diagnostic.config(previous)
end
compare("autocommands", {}, {
  { event = "BufEnter", group_name = "test", command = "echo", pattern = "*.lua" },
  { event = "TextChanged", command = "<lua: ...>", pattern = "*", desc = "did change" },
  { event = "BufWritePost", command = "", pattern = "*.txt", callback = function() end, desc = "save" },
  { event = "TextChanged", command = "", pattern = "*" },
}, "value ordinal")
compare("commands", {}, {
  { name = "Sample", bang = true, register = true, bar = true, nargs = "*", complete = "file", definition = "run\nnow" },
  { name = "Short", bang = false, nargs = "0", definition = "" },
}, "value ordinal name bang nargs complete definition")
if native then
  local decoded={tag='a',filename='name/t.lua',path=cwd..'/name/t.lua',scode='abc',lnum=3,col=1,kind='var',pattern='^abc$',direction='/',source_lnum=6}
  local row=m.gen_from_ctags({bufnr=b})('raw',decoded)
  for k,v in pairs(decoded) do assert(row[k]==v,k) end
  assert(row.ordinal=='name/t.lua: a')
end
local exports=vim.tbl_keys(m)
table.sort(exports)
record(exports,'public make_entry exports')
if native then assert(count==#checks)
else local f=assert(io.open(oracle,'wb')); f:write(vim.mpack.encode(checks));f:close() end
print((native and 'native' or 'upstream')..' stock: '..count..' checks')
