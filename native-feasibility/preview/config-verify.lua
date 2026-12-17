local a=vim.api
local cfg=require('telescope.config').values
local p=require('telescope.previewers')
local tmp=vim.fn.tempname()..'.lua'
vim.fn.writefile({'local x = 1','return x'},tmp)
local buf=a.nvim_create_buf(false,true)
local win=a.nvim_open_win(buf,false,{relative='editor',row=0,col=0,width=55,height=8})
local status={layout={preview={winid=win,bufnr=buf}}}
local row={filename=tmp}
local old=cfg.preview
cfg.preview=false
assert(p.vim_buffer_vimgrep.new({})==false)
assert(p.vim_buffer_cat.new({preview=false})==false)
assert(p.vim_buffer_cat.new({preview=true}))
local calls=0
local hook=function(path,buf,opts)
  assert(path==tmp)
  assert(a.nvim_buf_is_valid(buf))
  assert(opts.preview.treesitter==false)
  calls=calls+1
  return true
end
cfg.preview={treesitter=false,timeout=650,filesize_limit=1,filetype_hook=hook}
local opts={preview={timeout=600}}
local grep=p.vim_buffer_vimgrep.new(opts)
assert(opts.preview.timeout==600 and opts.preview.filesize_limit==1 and opts.preview.filetype_hook==hook)
grep:preview(row,status)
assert(vim.wait(1750,function()return calls==2 and vim.bo[grep.state.bufnr].syntax=='lua' end,5))
grep:teardown()
cfg.preview=old
local previous_env=cfg.set_env
cfg.set_env={TELESCOPE_SHIP_TERM_TEST='global-term-env'}
for _,name in ipairs({'global-term-env','override-term-env'}) do
  local term=p.new_termopen_previewer({
    env=name=='override-term-env' and {TELESCOPE_SHIP_TERM_TEST=name} or nil,
    get_command=function()return {'printenv','TELESCOPE_SHIP_TERM_TEST'}end,
  })
  term:preview(row,status)
  assert(vim.wait(2000,function()
    return a.nvim_buf_get_lines(term.state.termopen_bufnr,0,1,false)[1]==name
  end,5),name)
  term:teardown()
end
cfg.set_env=previous_env
if a.nvim_win_is_valid(win)then a.nvim_win_close(win,true)end
assert(vim.fn.delete(tmp)==0)
print('native preview config: global disable/local opt in, per-key merge, hooks, syntax fallback and terminal environment overrides OK')
