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

local utils=assert(require('telescope.utils'))
if native then assert(debug.getinfo(utils.transform_path).what=='C') end
local oracle=out..'/utils.mpack'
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
local function one(key,...)
  record({utils[key](...)},key..' '..vim.inspect({...}))
end
local raw = string.char(255)
local samples = {
  "/", "///", "~", "~/src/foo", "$HOME////a///b.txt", "$SHIP_UNSET_XYZ/foo",
  "a.b.c.d", "file.test.js", ".vimrc", "trailing.", "foo", "dir/dir/file",
  "a dir/a name", "a\nfile", [[path\with\literal\backslash]], ".hidden/file", "..dir/child/main",
  "~/docs/../file", "file://foo", "https://example.com/app?id=2", "mailto:a@example.com",
  "a+-.9:ok", "a:", "a:1", "a::b", "9a:bad", "http:path", [[C:\Users\name\path]],
  [[D:\dir:name\path:28:3]], "a///b/../c", "emoji/🍊/école/漢字.txt", "binary/" .. raw .. "/end",
  "./path/./name", "foo/bar/ex/", "foo//bar///baz/file", "a/.~cfg/.foo/a.txt",
  "/home/user/projects/test", "/home/user/projects/test/f.txt", "/home/user/projects/test2/f.txt",
  "file.txt:12:4", "file:12:", "file:::4:5:6", "dir/file:-9:0", "a:0xa:033",
  "a:1.2: 3 ", "::1::2:", "name:1e3", "file:99foo:4", "file::", "file:1:2:3:", "",
}
for _, value in ipairs(samples) do
  for _, key in ipairs({ "is_uri", "path_expand", "path_tail", "file_extension", "__separate_file_path_location" }) do
    one(key, value)
  end
end
local cwd = "/home/user/projects/test"
local displays = {
  {}, { "tail" }, { tail = true }, { "absolute" }, { absolute = true },
  { "hidden" }, "hidden", { hidden = true },
  { "shorten" }, { shorten = 2 }, { shorten = { len = 2, exclude = { 1, 3, -1 } } },
  { shorten = { len = 1, exclude = { -1 } } }, { shorten = { len = 2, exclude = {} } },
  { "truncate" }, { truncate = 5 }, { "filename_first" },
  { filename_first = { reverse_directories = true } }, { "absolute", "filename_first" },
  { "shorten", "truncate", "filename_first" }, { "tail", "shorten" },
  function(_, s) return s:upper(), { { { 0, 1 }, "Title" } } end,
}
for _, value in ipairs(samples) do
  for _, display in ipairs(displays) do
    local a = { cwd = cwd, __length = 12, __prefix = 2, path_display = display }
    record({ utils.transform_path(a, value) },
      "transform_path " .. vim.inspect({ display, value }))
  end
end
for _,spec in ipairs({{unrelated='tail'},{[5]='tail'},{alias='hidden'},{other='filename_first'}}) do
  record({utils.transform_path({path_display=spec},'a/b/c/file.lua')},'sparse path_display')
end
if native then
  assert(not pcall(utils.merge_styles,nil,{{{0,1},'A'}},2))
  assert(not pcall(utils.merge_styles,'bad',{{{0,1},'A'}},2))
  assert(not pcall(require('telescope.pickers.entry_display').create,{}))
end
for _, item in ipairs({
  "lua/telescope/init.lua", "lua/telescope/finders.lua", "lua/telescope/finders/async_job_finder.lua",
  "plugin/telescope.lua", "src/dir/dir/dir/dir/foo.tt", "src/dir/dir/other.ts", "lib/dir/dir/others.ts",
  "/root/a", "/root/b", "name", "name", "/root/a", "",
}) do one("path_smart", item) end

-- Stress incremental smart-path rendering: earlier labels may become more
-- specific after a new result arrives. Repeated labels must not become stale.
local history = { "source/alpha/test/a/b/c/d/long.lua", "a///b", "/one/two/", "/" }
for i = 1, 96 do
  local next_path = ("source/alpha/%d/same/%d/name_%d.lua"):format(i % 7, i % 13, i * i % 29)
  history[#history + 1] = next_path
  one("path_smart", next_path)
  one("path_smart", history[1 + (i * 37) % #history])
end
for i = #history, 1, -1 do one("path_smart", history[i]) end

for _, value in ipairs({ "a b", "a bc", "abc", "a", "", " ", "a  b   ", "  a b", "a b c d", "hello  ", "abc: test: x" }) do
  for _, pattern in ipairs({ " ", "%s+", ": ", "[ab]" }) do
    for _, limit in ipairs({ -1, 0, 1, 2, 3 }) do one("max_split", value, pattern, limit) end
  end
end
for _, command in ipairs({ {}, { "status", "--short" }, { "log", "a b", "", "c" } }) do
  one("__git_command", command, { gitdir = "a path", toplevel = "/foo" })
  one("__git_command", command, {})
end
for _, s in ipairs({ "\nhi\r\nmore\n", "", "abc\n\n", "first\r\nsecond" }) do one("split_lines", s) end
for _, value in ipairs({ "plain", "a b", "\t <TAB> " .. string.char(6) }) do
  one("display_termcodes",value)
end

local results = { { kind = "Method" }, { kind = "Struct" }, { kind = "Function" } }
for _, opts in ipairs({ {}, { symbols = "method" }, { ignore_symbols = { "FUNCTION" } }, { symbols = { "struct", "Method" } } }) do
  local result=utils.filter_symbols(results,opts,utils.reverse_table)
  record(result,'filter_symbols'); record(opts,'filter_symbols options')
end
local cmd={ 'sh','-c', 'printf "one\\n\\nthree\\n"; printf "other\\n" >&2; exit 3' }
record({utils.get_os_command_output(cmd)},'output')
record(cmd,'command after removal')
for _,name in ipairs({'file.lua','folder/unknown','unknown.hello.world','test.spec.ts'}) do
  for _,flag in ipairs({false,true}) do
    one('get_devicons',name,flag)
    one('transform_devicons',name,'label',flag)
  end
end
one('if_nil',nil,nil,4)
one('if_nil',false,true)
one('if_nil')
assert(not pcall(utils.flatten,{{nonlist=true}}))
record({utils.flatten({{},{{},1},{1,2},3,{4,5}})},'flatten')
record({utils.get_lazy_default(nil,function() return 1,2,3 end)},'lazy')
record({utils.make_default_callable(function(opts) return opts end,{a=1,b=2}).new({a=2})},'defaults')
for _,spec in ipairs({{},'hidden',{'hidden'},{'tail'},{hidden=true},{hidden=false}}) do one('is_path_hidden',{path_display=spec}) end
for _,offset in ipairs({0, 2, -5, '3.5', 0.125}) do
  local left, pair, group = {{{0, 3},'A'}}, {'1.25','6'}, {'Test','Link'}
  local right = {{pair,group}, {{1,2},'B'}}
  local result=utils.merge_styles(left,right,offset)
  assert(rawequal(result,left) and rawequal(left[2],right[1]) and not rawequal(left[2][1],pair))
  assert(rawequal(result[2][2],group))
  record({left,right,pair},'merge_styles')
end
for _,bad in ipairs({false, 'not a list', {{}}, {{false}}, {{{1}}}, {{{false,2}}}}) do
  assert(not pcall(utils.merge_styles, {}, bad, 2))
end
assert(not pcall(utils.merge_styles, {}, {{{1,2},'A'}}))
assert(pcall(utils.merge_styles, {}, {}))
local log = require 'telescope.log'
local original_warn, warnings = log.warn, {}
log.warn = function(...) warnings[#warnings + 1] = {...} end
assert(not pcall(utils.transform_path, {path_display=false}, 'dir/sub/path.txt'))
for _,spec in ipairs({'tail', 1, true, 'hidden'}) do
  one('transform_path',{path_display=spec},'dir/sub/path.txt')
end
log.warn = original_warn
record(warnings,'invalid path_display warnings')
local names=vim.tbl_keys(utils);table.sort(names);record(names,'export names')
if native then assert(count==#checks)
else local f=assert(io.open(oracle,'wb')); f:write(vim.mpack.encode(checks));f:close() end
print((native and 'native' or 'upstream')..' utils: '..count..' checks')
