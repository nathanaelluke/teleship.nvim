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
local from = assert(require('telescope.from_entry'))
if native then
  assert(debug.getinfo(m.gen_from_file).what=='C')
  assert(debug.getinfo(from.path).what=='C')
end
local oracle=out..'/files.mpack'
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
local raw=string.char(0,255,13,10)
local hostile={'',' ',':1:2:bad','one:0003:010:ok','file:0:0:','broken:2:','a:1:two',
  [[C:\dir:name\thing.txt:1:42:xx:1:xx]],'/tmp/file:7:tail:3:1:more','a:1::3:9:tail',raw..':3:4:'..raw,
  '😀:03:07:entrée','a:000000000000000000000000007:6:garbage','a:2:10000000000000000000:text'}
math.randomseed(1729)
local alphabet={'a',':','1',':','é','面',':','0','\n',' ','\t',raw,'7'}
for i=1,1500 do
  local s={}
  for _=1,math.random(0,40) do s[#s+1]=alphabet[math.random(#alphabet)] end
  if i%3==0 then s[#s+1]=':2:6:x' end
  hostile[#hostile+1]=table.concat(s)
end
for _,mode in ipairs({'col','line','file'}) do
  local opts={__inverted=mode=='line',__matches=mode=='file',disable_devicons=true,cwd=cwd}
  local make=m.gen_from_vimgrep(opts)
  for i,line in ipairs(hostile) do
    local e=make(line)
    assert(rawget(e,'filename')==nil)
    record({e.filename,e.lnum,e.col,e.text,e.value,e.ordinal},mode..' parse '..i)
    record({rawget(e,'filename'),rawget(e,'lnum'),rawget(e,'col'),rawget(e,'text')},mode..' cache '..i)
  end
end
local function compare(kind,opts,values,keys)
  local make=m['gen_from_'..kind](opts)
  for _,value in ipairs(values) do
    local entry=make(value)
    local label=kind..' '..vim.inspect(value)
    local meta={}
    for key in keys:gmatch('%S+') do meta[key]=entry[key] end
    record(meta,label..' metadata')
    if kind=='quickfix' then assert(rawequal(entry.value,value)) end
    opts.last_styles=nil; local ok,a,b=pcall(entry.display,entry)
    assert(ok,a)
    record({a,b},label..' render')
    if opts.last_styles then assert(rawequal(b,opts.last_styles)) end
  end
end
local function custom(opts,path)
  assert(type(opts)=='table')
  opts.last_styles={{{0,1},'Normal'}}
  return '['..path..']',opts.last_styles
end
local specs={{},{'tail'},{'absolute'},{'hidden'},'hidden',{shorten=true},{shorten=2},
  {shorten={len=2,exclude={1,-1}}},{filename_first=true},{filename_first={reverse_directories=true}},custom}
local icon=vim.env.ENTRY_ICONS~=nil
if icon then specs={{},{'tail'},{filename_first=true}} end
for _,spec in ipairs(specs) do
  for _,mode in ipairs({'col','line','file'}) do
    for _,flag in ipairs({'base','only_sort_text','disable_coordinates','show_line'}) do
      local opts={__inverted=mode=='line',__matches=mode=='file',disable_devicons=not icon,cwd=cwd,path_display=spec}
      opts[flag]=flag~='show_line'
      compare('vimgrep',opts,{[[C:\x:y\test:002:03:foo:bar]],'space file.lua:2:1:  hello ','f:1:90:',
        'lib/src/foo.test.js:04:022:abc',cwd..'/folder/test.lua:9:02: line','folder/sub/kit.c:1:2:tail'},
        'value ordinal filename text lnum col cwd path')
    end
  end
  compare('file',{cwd=cwd,disable_devicons=not icon,path_display=spec},
    {'space file.lua','missing.txt',cwd..'/space file.lua','folder/tail.md','folder/test.lua','dir/file.test.ts','./folder/../folder/test.lua','étoile/中文/🌟.c'},
    'value ordinal cwd path filename')
  compare('file',{cwd=cwd,disable_devicons=not icon,path_display=spec,file_entry_encoding='latin1'},
    {'caf'..string.char(233)},'value ordinal filename')
  for _,flags in ipairs({{}, {trim_text=true},{show_line=false}}) do
    flags.path_display=spec
    compare('quickfix',flags,{
      {lnum=1,col=2,text=' A | b |   c  ',start=10,finish=20,filename='foo/a.txt'},
      {lnum=12345,col=987,text='\t\v \n   ',bufnr=0},
      {lnum=0,col=0,text='  :  |  | hello\n'..raw,filename=''},
    },'value ordinal bufnr filename text lnum col start finish')
  end
end
for _,v in ipairs({{path=cwd..'/space file.lua',filename='unused'},{filename=cwd},{value='missing'},
  {value='[No Name]'},{filename='space file.lua'},{path='$ENTRY_FIXTURE_PATH/space file.lua'},{value='~/nonexistent'},
  {value='ssh://server/foo'},{path='/tmp////'}}) do
  for _,valid in ipairs({false,true}) do
    for _,escape in ipairs({false,true}) do record({from.path(v,valid,escape)},'from_entry '..vim.inspect(v)) end
  end
end
if native then
  local make=m.gen_from_vimgrep({cwd=cwd})
  local weak=setmetatable({},{__mode='v'})
  local function decoded()
    local raw='dir/a:4:8:data:6:3:text'
    local match={__telescope_grep_record=raw,filename='dir/a:4:8:data',lnum=6,col=3,text='text'}
    local row=make(raw,match)
    weak[1],weak[2]=match,row
    assert(rawget(row,'filename')==nil and next(row)==1 and next(row,1)==nil)
    return row
  end
  local kept=decoded()
  collectgarbage();collectgarbage()
  assert(weak[1] and weak[2] and kept.filename=='dir/a:4:8:data' and kept.lnum==6)
  kept=nil
  collectgarbage();collectgarbage()
  assert(next(weak)==nil)
  local changed=decoded()
  changed[1]='after.lua:3:2:changed'
  assert(changed.filename=='after.lua' and changed.lnum==3 and changed.text=='changed')
  assert(make('plain:5:1:text',{}).filename=='plain')
end
if native then assert(count==#checks)
else local f=assert(io.open(oracle,'wb')); f:write(vim.mpack.encode(checks));f:close() end
print((native and 'native' or 'upstream')..' files: '..count..' checks')
