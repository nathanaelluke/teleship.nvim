-- No telescope.state preload: the entry displayer may be the first client.
local env,api=vim.env,vim.api
local reference=env.TELESCOPE_AUDIT_PHASE=='reference'
local oracle=assert(env.TELESCOPE_AUDIT_ORACLE)..'.display'
if reference then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd.runtime('plugin/telescope.lua')
else
  vim.opt.rtp:prepend(assert(env.TELESCOPE_AUDIT_RUNTIME))
end
require('telescope').setup({})
vim.o.columns,vim.o.lines=142,38
local buf=api.nvim_get_current_buf()
api.nvim_buf_set_name(buf,'telescope-column-probe.txt')
api.nvim_buf_set_lines(buf,0,-1,false,{'alpha','beta'})
vim.diagnostic.set(api.nvim_create_namespace('column-probe'),buf,{
  {lnum=1,col=0,message='bad gamma',severity=1},
})
api.nvim_create_user_command('ColumnProbe',function()end,{desc='Column width probe'})
vim.fn.setqflist({{bufnr=buf,lnum=1,col=1,text='item'}})
local rows={}
local function run(name,text)
  local picker,complete
  require('telescope.builtin')[name]{
    initial_mode='normal',previewer=false,disable_devicons=true,default_text=text,
    attach_mappings=function(prompt)
      picker=require('telescope.actions.state').get_current_picker(prompt)
      return true
    end,
    on_complete={function()complete=true end},
  }
  assert(vim.wait(2000,function()return complete and picker and picker:get_selection() end,5),name)
  local selected=picker:get_selection()
  local rendered=type(selected.display)=='function' and selected:display() or selected.display
  rows[name]={title=picker.preview_title,rendered=rendered}
  require('telescope.actions').close(picker.prompt_bufnr)
end
run('diagnostics')
run('commands','ColumnProbe')
run('quickfix')
if reference then
  local out=assert(io.open(oracle,'wb'));out:write(vim.mpack.encode(rows));out:close()
else
  local inp=assert(io.open(oracle,'rb'))
  local expected=vim.mpack.decode(inp:read('*a'));inp:close()
  assert(vim.deep_equal(rows,expected),vim.inspect({expected=expected,actual=rows}))
  print('PASS cold-start display widths and disabled-pane metadata: diagnostics, commands, quickfix')
end
