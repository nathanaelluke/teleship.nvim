-- Test driver only, never on runtimepath. Every implementation function
-- below is called through the native entry points built from Ship.
local p = assert(require('telescope_preview'))
local api = vim.api
for _, fn in ipairs({'file','command','invoke','live','cancel','buffer_previewer_maker'}) do
  assert(debug.getinfo(p[fn], 'S').what == 'C', fn)
end
local function eq(got,expected)
  assert(vim.deep_equal(got,expected), vim.inspect({got=got,expected=expected}))
end
local function lines(b) return api.nvim_buf_get_lines(b,0,-1,false) end
local src = api.nvim_get_current_buf()
local win = api.nvim_get_current_win()
local buf = api.nvim_create_buf(false,true)
api.nvim_win_set_buf(win,buf)
local path = vim.env.PREVIEW_FIXTURE
local expected = {'a','bébé','','z\0!b\255'}
local count = 0
local function done(b)
  eq(b,buf)
  eq(lines(b),expected)
  count=count+1
end
vim.bo[buf].modifiable=false
assert(p.buffer_previewer_maker(path,buf,{winid=win,lnum=2,callback=done}))
eq(count,1)
eq(api.nvim_win_get_cursor(win),{2,0})
local ns = api.nvim_create_namespace('telescope.previewers')
local marks = api.nvim_buf_get_extmarks(buf,ns,0,-1,{details=true})
assert(#marks==1 and marks[1][2]==1 and marks[1][4].hl_group=='TelescopePreviewLine')
local no,reason = p.file(path..'.does-not-exist',buf,{callback=done})
assert(not no and reason:match('ENOENT'),reason)
eq(count,1)
eq(lines(buf),expected)
no,reason = p.file(path,buf,{preview={filesize_limit=0}})
assert(not no and reason:find('filesize_limit'),reason)
assert(p.file(path,buf,{preview={filesize_limit=false}}))
eq(#api.nvim_buf_get_extmarks(buf,ns,0,-1,{}),0)
local scratch={'in memory','not saved','third','fourth'}
api.nvim_buf_set_lines(src,0,-1,false,scratch)
assert(p.live(src,buf,{winid=win,lnum=1,lnend=3,col=2,colend=5}))
eq(lines(buf),scratch)
eq(api.nvim_win_get_cursor(win),{2,0})
eq(#api.nvim_buf_get_extmarks(buf,ns,0,-1,{}),3)
assert(p.command({'printf','%s\n%s\n','a;b','$(false)'},buf,{winid=win,lnum=2}))
eq(lines(buf),{'a;b','$(false)'})
eq(api.nvim_win_get_cursor(win),{2,0})
no,reason=p.command({'false'},buf)
assert(not no and reason:find('status 1'), reason)
no,reason=p.command('printf untrusted',buf)
assert(not no and reason:find('argv'), reason)
local entry,status={},{}
local custom={}
function custom:preview(e,st)
  assert(self==custom and e==entry and st==status)
  return entry
end
assert(p.invoke(custom,entry,status)==entry)
function custom:preview() error('known fixture failure') end
no,reason = p.invoke(custom,entry,status)
assert(not no and reason:find('known fixture failure'),reason)
-- The synchronous system wait can be re-entered by a libuv timer. Cancelling
-- from that callback must prevent a late write even on the same buffer.
local timer=vim.uv.new_timer()
timer:start(5,0,function() timer:close(); p.cancel(buf) end)
no,reason=p.command({'sleep','0.08'},buf,{callback=done})
assert(not no and reason=='superseded',reason)
eq(lines(buf),{'a;b','$(false)'})
eq(count,1)
for _=1,100 do assert(p.file(path,buf,{callback=done})) end
eq(count,101)
local async, failures = 0, {}
local watched = {winid=win,lnum=2,callback=function(b) eq(b,buf); async=async+1 end,
  on_error=function(e,b) eq(b,buf); table.insert(failures,e) end}
assert(p.file_async(path,buf,watched)); assert(async==0)
assert(vim.wait(2000,function() return async==1 end),vim.inspect(failures))
eq(lines(buf),expected)
assert(p.file_async(path..".not-real",buf,watched))
assert(vim.wait(2000,function() return #failures==1 end)); assert(failures[1]:match("ENOENT"))
assert(p.command_async({"printf","real\nasync\n"},buf,watched)); assert(async==1)
assert(vim.wait(2000,function() return async==2 end), vim.inspect(failures))
eq(lines(buf),{"real","async"})
assert(p.file_async(path,buf,watched))
assert(p.command_async({"sleep","0.1"},buf,watched))
assert(p.command_async({"printf","fresh"},buf,watched))
assert(vim.wait(2000,function() return async==3 end), vim.inspect(failures))
vim.wait(160)
eq(async,3); eq(lines(buf),{"fresh"}); eq(#failures,1)
assert(p.file_async(path,buf,watched)); p.cancel(buf); vim.wait(20)
eq(async,3); eq(lines(buf),{"fresh"})
assert(p.prepare(path,buf,win,2))
assert(vim.wait(1500,function() return vim.deep_equal(lines(buf),expected) end))
eq(api.nvim_win_get_cursor(win),{2,0})
local huge=path..'.large'
local fh=assert(io.open(huge,'wb'))
fh:write(('X'):rep(1048575),'\r\nend\r')
fh:close()
assert(p.prepare(huge,buf,win,2))
assert(vim.wait(2000,function() return api.nvim_buf_line_count(buf)==2 end))
eq(#lines(buf)[1],1048575)
eq(lines(buf)[2],'end\r')
assert(os.remove(huge))
-- The host can synchronously re-enter from a process launcher. Its older
-- handle must not displace or later cancel the replacement.
local old_system,held,killed=vim.system,{},{}
vim.system=function(args,settings,callback)
  local label=args[1]
  held[label]=callback
  if label=='outer' then assert(p.command_async({'inner'},buf,watched)) end
  return {kill=function(_,signal)assert(signal==15);killed[#killed+1]=label end}
end
assert(p.command_async({'outer'},buf,watched))
eq(killed,{'outer'})
p.cancel(buf)
eq(killed,{'outer','inner'})
held.outer({code=0,stdout='obsolete'})
held.inner({code=0,stdout='also obsolete'})
vim.system=old_system
assert(p.command_async({'printf','current'},buf,watched))
assert(vim.wait(1500,function()return lines(buf)[1]=='current' end))
eq(async,4)
assert(p.prepare(path..'.missing',buf,win,2))
assert(vim.wait(1500,function()return vim.deep_equal(lines(buf),{''}) end))
-- Repeated cancellation reclaims the per-buffer generation slot without
-- permitting older callbacks to revive on the same target.
p.cancel(buf)
assert(debug.getregistry()['telescope.native.preview.serial'][buf]==nil)
api.nvim_buf_delete(buf,{force=true})
no,reason=p.file(path,buf)
assert(not no and reason=='invalid preview buffer',reason)
print('native preview: byte-safe file, live buffer, argv, cursor/range, callbacks, reentry and lifecycle OK')
