-- File preview parity tests: genuine Neovim API and asynchronous libuv I/O.
local api=vim.api
local p=require('telescope.previewers')
local buf=api.nvim_create_buf(false,true)
local win=api.nvim_open_win(buf,false,{relative='editor',row=0,col=0,width=48,height=9})
local path=vim.env.PREVIEW_FIXTURE
local fixtures={}
local function asset(name,bytes)
  local file=path..name
  local fd=assert(io.open(file,'wb'));fd:write(bytes);fd:close()
  fixtures[#fixtures+1]=file
  return file
end
local function eq(a,b) assert(vim.deep_equal(a,b),vim.inspect({got=a,want=b})) end
local function lines() return api.nvim_buf_get_lines(buf,0,-1,false) end
local function marks() return api.nvim_buf_get_extmarks(buf,api.nvim_create_namespace('telescope.previewers'),0,-1,{details=true}) end
local function label(text)
  for _,m in ipairs(marks()) do
    if m[4].virt_text and vim.trim(m[4].virt_text[1][1])==text then return true end
  end
end
local failures={}
local function render(file,opts)
  opts=opts or {};opts.winid=win
  opts.on_error=function(e) failures[#failures+1]=e end
  assert(p.buffer_previewer_maker(file,buf,opts))
end
local function wait(fn,name) assert(vim.wait(1800,fn,4),name..' '..vim.inspect(failures)) end
local lua=asset('.lua','local a = 1\nreturn a\n')
local history={}
local args={
  preview={treesitter=false,filetype_hook=function(file,b,o)
    eq(file,lua);eq(b,buf);eq(o.ft,'lua')
    history[#history+1]=o.ft
    return true
  end},
  callback=function(b) eq(b,buf);history[#history+1]='loaded' end
}
render(lua,args)
wait(function()return #history==3 end,'known ft hooks')
eq(history,{'lua','lua','loaded'})
eq(vim.bo[buf].syntax,'lua')
eq(args.preview.filesize_limit,25)
eq(args.preview.highlight_limit,1)
eq(args.preview.timeout,250)
eq(args.preview.msg_bg_fillchar,'╱')
local blocked=false
render(lua,{preview={filetype_hook=function() blocked=true;return false end},callback=function()error('blocked callback')end})
wait(function()return blocked end,'veto')
local huge=asset('.long',('x'):rep(300))
render(huge,{preview={filesize_limit=0.0001}})
wait(function()return label('File exceeds preview size limit') end,'size')
eq(#lines(),9);eq(lines()[1],('╱'):rep(48))
local sized
render(huge,{preview={filesize_limit=0,filesize_hook=function(file,b,opts) sized={file,b,opts.preview.filesize_limit} end}})
wait(function()return sized~=nil end,'size hook')
eq(sized,{huge,buf,0})
render(huge,{preview={timeout=0,msg_bg_fillchar='x'}})
wait(function()return label('Previewer timed out') end,'timeout')
eq(lines()[1],('x'):rep(48))
local timed=false
render(huge,{preview={timeout=0,timeout_hook=function() timed=true end}})
wait(function()return timed end,'timeout hook')
local done=false
render(huge,{preview={timeout=false,filesize_limit=false},callback=function()done=true end})
wait(function()return done end,'limits disabled')
eq(lines(),{('x'):rep(300)})
eq(#marks(),0)
local latin=asset('.latin','caf\233\r\nfin\233')
render(latin,{file_encoding='latin1'})
wait(function()return lines()[1]=='café' end,'iconv')
eq(lines(),{'café','finé'})
local opaque=asset('.opaque','\0\1\2\0\0\0\0\0')
if vim.fn.executable('file')==1 then
  local mime
  render(opaque,{preview={check_mime_type=true,mime_hook=function(file,b) mime={file,b} end}})
  wait(function()return mime~=nil end,'MIME hook')
  eq(mime,{opaque,buf})
  render(opaque,{preview={check_mime_type=true}})
  wait(function()return label('Binary cannot be previewed') end,'binary label')
end
local current
render(lua,{preview={highlight_limit=0,treesitter=false},callback=function()current=true end})
wait(function()return current end,'highlight limit')
eq(vim.bo[buf].syntax,'')
eq(failures,{})
for _,f in ipairs(fixtures)do assert(os.remove(f))end
print('native file previews: typed hooks, fractional limits, timed splitting, overlays, MIME, encoding, highlighting OK')
