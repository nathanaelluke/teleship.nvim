local api=vim.api
local p=require('telescope.previewers')
local root=vim.fn.tempname()..'/builtin'
vim.fn.mkdir(root,'p')
local path=root..'/tags.lua'
vim.fn.writefile({'-- demo','function f()','end','-- *topic*','function f()','end','builtin.example = 1'},path)
local function preview(kind)
  local placeholder=api.nvim_create_buf(false,true)
  local win=api.nvim_open_win(placeholder,false,{relative='editor',row=0,col=0,width=46,height=7})
  local o=p[kind].new({})
  local function go(row,want)
    row.filename=path
    o:preview(row,{layout={preview={winid=win}}})
    assert(vim.wait(1400,function()return api.nvim_win_get_cursor(win)[1]==want end,5),
      kind..': '..vim.inspect(api.nvim_win_get_cursor(win)))
    local m=api.nvim_buf_get_extmarks(o.state.bufnr,api.nvim_create_namespace('telescope.previewers'),0,-1,{details=true})
    assert(m[1] and m[1][4].hl_group=='TelescopePreviewMatch',vim.inspect(m))
  end
  return go,function()o:teardown();if api.nvim_win_is_valid(win) then api.nvim_win_close(win,true) end end
end
local go,close=preview('ctags')
go({pattern='^function f()$',direction='/',source_lnum=4},5)
go({pattern='^function f()$',direction='?',source_lnum=3},2)
go({scode='^function f()$',direction='?'},5)
go({lnum=3},3)
close()
go,close=preview('help')
go({cmd='/*topic*'},4)
close()
go,close=preview('builtin')
go({text='example'},7)
close()
vim.fn.delete(vim.fs.dirname(root),'rf')
print('native public search previews: tag direction, duplicate hints, line numbers, help and builtin anchors OK')
