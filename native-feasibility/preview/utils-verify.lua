local api=vim.api
local p=require('telescope.previewers')
local u=require('telescope.previewers.utils')
local buf=api.nvim_create_buf(false,true)
local function eq(a,b)assert(vim.deep_equal(a,b),vim.inspect({got=a,want=b}))end
local function lines()return api.nvim_buf_get_lines(buf,0,-1,false)end
eq(u.timed_split_lines('a\r\nb\n\nc\r',{preview={timeout=false}}),{'a','b','','c\r'})
assert(u.timed_split_lines(('x'):rep(210),{start_time=0,preview={timeout=1}})==nil)
assert(u.binary_mime_type('application/octet-stream') and not u.binary_mime_type('application/json'))
eq(u.filetype_detect('scratch.lua'),'lua')
local path=vim.env.PREVIEW_FIXTURE..'.opaque-unknown'
local fd=assert(io.open(path,'wb'));fd:write('#!/usr/bin/env python3\nprint(1)\n');fd:close()
eq(u.filetype_detect(path),'python')
assert(os.remove(path))
local cached=false
api.nvim_buf_set_lines(buf,0,-1,false,{'cached'})
p.buffer_previewer_maker(path,buf,{bufname=path,callback=function(b)cached=b end})
eq(cached,buf);eq(lines(),{'cached'})
local history={}
local callback=function(b,data)
  assert(b==buf)
  history[#history+1]=data or 'cached'
end
u.job_maker({'tr','a-z','A-Z'},buf,{writer={'printf','a\nb\n'},callback=callback})
assert(vim.wait(2000,function()return #history==1 end,5))
eq(history[1],{'A','B'});eq(lines(),{'A','B'})
u.job_maker({'printf','x\n'},buf,{mode='append',callback=callback})
assert(vim.wait(2000,function()return #history==2 end,5))
eq(history[2],{'x'});eq(lines(),{'A','B','x'})
u.job_maker({'false'},buf,{bufname='a',value='a',callback=callback})
eq(history[3],'cached')
local from_fast=false
local raw_fixture=vim.env.PREVIEW_FIXTURE
local timer=vim.uv.new_timer()
timer:start(4,0,function()
  timer:close()
  p.buffer_previewer_maker(raw_fixture,buf,{callback=function(b)
    assert(not vim.in_fast_event());from_fast=b
  end})
end)
assert(vim.wait(2000,function()return from_fast==buf end,5))
eq(lines()[1],'a')
print('native preview utils: filetype, MIME, cache, deferred fast event, writer pipeline, insert/append OK')
