-- Real directory records, symlinks, punctuation and cross-page cancellation.
local p=require('telescope.previewers')
local api=vim.api
local buf=api.nvim_create_buf(false,true)
local root=vim.fn.tempname()
vim.fn.mkdir(root..'/zz','p')
local function write(n)
  local f=assert(io.open(root..'/'..n,'wb'))
  assert(f:write('abc'));f:close()
end
write('.dot');write('a\tb');write('b\nc')
assert(vim.uv.fs_symlink(root..'/.dot',root..'/link'))
local function lines()return api.nvim_buf_get_lines(buf,0,-1,false)end
local function marks()return api.nvim_buf_get_extmarks(buf,api.nvim_create_namespace('telescope.previewers'),0,-1,{details=true})end
local errors={}
local count=0
local function run(short)
  local opts={preview={ls_short=short}, callback=function(b) assert(b==buf);count=count+1 end,
    on_error=function(e) errors[#errors+1]=e end}
  assert(p.buffer_previewer_maker(root,buf,opts))
end
local function wait(n) assert(vim.wait(3000,function()return count==n end,5),vim.inspect(errors))end
run(true);wait(1)
assert(vim.deep_equal(lines(),{'zz','.dot','a\tb','b\\nc','link'}),vim.inspect(lines()))
assert(#marks()==5 and marks()[1][4].hl_group=='TelescopePreviewDirectory')
run(false);wait(2)
assert(#lines()==5 and lines()[1]:match('^d.*zz$') and lines()[5]:match('link %-> %.dot$'),vim.inspect(lines()))
assert(#marks()==75,#marks())
local user=vim.uv.os_get_passwd().username
assert(lines()[1]:find(user,1,true),lines()[1])
for i=1,385 do write(string.format('file-%04d',i))end
run(false);run(true);wait(3)
assert(#lines()==390 and #marks()==390)
assert(lines()[1]=='zz' and lines()[389]=='file-0385' and lines()[390]=='link')
vim.wait(80)
assert(#errors==0 and count==3)
assert(vim.fn.delete(root,'rf')==0)
print('native directory preview: hidden entries, symlinks, colors, byte names, 390 rows and cancellation OK')
