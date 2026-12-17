
-- Test-only: eliminate the LuaJIT trace snapshot retention of local variables.
if jit then jit.off(); jit.flush() end
local a=vim.api
local E=vim.env
if E.R then vim.opt.rtp:prepend(E.R) end
local T=require('telescope')
assert(debug.getinfo(T.setup,'S').what=='C')
assert(not pcall(require,'plenary.async'))
vim.o.columns,vim.o.lines=155,48
T.setup{defaults={history=false,cache_picker=false,preview={treesitter=false},initial_mode='normal',layout_config={preview_cutoff=0},sorting_strategy='ascending'}}
local P,F,Ps,A,AS= require('telescope.previewers'),require('telescope.finders'),require('telescope.pickers'),require('telescope.actions'),require('telescope.actions.state')
local origw,origb=a.nvim_get_current_win(),a.nvim_get_current_buf()
a.nvim_buf_set_lines(origb,0,-1,false,{'not written to disk', 'line 2'})
a.nvim_win_set_cursor(origw,{2,1})
vim.fn.setreg('/','must be preserved')
local windows,buffers,idroots={}, {},setmetatable({},{__mode='v'})
local starts,paints,stale=0,0,0
a.nvim_create_autocmd('User',{pattern='TelescopePreviewerLoaded',callback=function(ev)
  assert(a.nvim_buf_is_valid(ev.buf))
  paints=paints+1
end})
local function facts()
 local v={}
 for _,b in ipairs(a.nvim_list_bufs())do if a.nvim_buf_is_valid(b) then v[b]=true end end
 return v
end
local valid_before=facts()
for i=1,110 do
 local file=a.nvim_get_runtime_file('doc/help.txt',false)[1]
 local custom=P.new_buffer_previewer{
   get_buffer_by_name=function(_,e)return e.path or e.value end,
   define_preview=function(self,e)
      local b=self.state.bufnr
      a.nvim_buf_set_lines(b,0,-1,false,{e.display..':'..i})
      starts=starts+1
      vim.schedule(function()
        -- The extension's scheduled callback guards its own state. The
        -- plugin must not reassign a canceled object to a new picker.
        if a.nvim_buf_is_valid(b) and not self.state.bufnr then stale=stale+1 end
      end)
   end,
 }
 local viewer
 if i%3==0 then viewer=P.vim_buffer_vimgrep.new{}
 elseif i%3==1 then viewer=custom
 else viewer={custom,P.new_termopen_previewer{get_command=function()return{'printf','temporary preview\n'}end}} end
 local entries={{display='alpha',ordinal='alpha',value=file,path=file,lnum=1},
                {display='beta',ordinal='beta',value='two',lnum=2}}
 local f=F.new_table{results=entries,entry_maker=function(e)return e end}
 local p=Ps.new({},{previewer=viewer,finder=f})
 assert(select('#',p:find())==0)
 local prompt=a.nvim_get_current_buf()
 assert(AS.get_current_picker(prompt)==p)
 if i%2==0 then
  assert(vim.wait(1500,function()return p:get_selection()~=nil end,4))
  p:set_selection(p:get_selection_row()==0 and 1 or 0)
 end
 if i%3==2 then A.cycle_previewers_next(prompt) end
 if i%4==1 then p:refresh(F.new_table{results={'fresh'}}) end
 if i%10==0 then vim.wait(25,function()return false end,3) end
 local w,b=p.results_win,p.results_bufnr
 A.close(prompt)
 assert(a.nvim_get_current_win()==origw and a.nvim_get_current_buf()==origb)
 assert(not a.nvim_win_is_valid(w) and not a.nvim_buf_is_valid(b))
 assert(not a.nvim_buf_is_valid(prompt) and AS.get_current_picker(prompt)==nil)
 idroots[i*4]=p; idroots[i*4+1]=f; idroots[i*4+2]=custom; idroots[i*4+3]=entries
 p,f,viewer,custom,entries=nil,nil,nil,nil,nil
end
if jit and jit.flush then jit.flush() end
assert(vim.wait(6000,function()
  collectgarbage();collectgarbage()
  return next(idroots)==nil and #a.nvim_list_wins()==1
end,8),vim.inspect({roots=vim.tbl_keys(idroots),wins=#a.nvim_list_wins()}))
assert(stale==0,#a.nvim_list_bufs())
local survivors=facts()
for b in pairs(survivors)do
  assert(valid_before[b],vim.inspect({b,a.nvim_buf_get_name(b),vim.bo[b].buftype,vim.bo[b].bufhidden}))
end
assert(vim.fn.getreg('/')=='must be preserved')
assert(vim.deep_equal(a.nvim_win_get_cursor(origw),{2,1}))
assert(a.nvim_buf_get_lines(origb,0,1,false)[1]=='not written to disk' and vim.bo[origb].modified)
print(('110 cycles, %d custom renders, %d live loaded events, canceled stale callbacks, zero leaked buffers/windows/weak roots'):format(starts,paints))

