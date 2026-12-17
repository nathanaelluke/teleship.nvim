-- Run unchanged in separate upstream and Ship Neovim processes.
local tele=require('telescope')
local reg=require('telescope._extensions')
local cmd=require('telescope.command')
local cfg=require('telescope.config').values
local seen,calls,invoked={},0,0
local exports={testing_reload=function()invoked=invoked+1;return 13,nil,42 end}
package.preload['telescope._extensions.testing_reload']=function()
 return tele.register_extension{
  exports=exports,
  setup=function(opts,global)
   assert(rawequal(global,cfg))
   calls=calls+1
   seen[#seen+1]=opts.setting
  end,
 }
end
tele.setup{extensions={testing_reload={setting='a'}}}
assert(rawget(tele.extensions,'testing_reload')==nil)
assert(tele.load_extension('testing_reload')==exports)
assert(calls==2 and table.concat(seen,',')=='a,a')
assert(tele.extensions.testing_reload==exports and calls==2)
tele.setup{extensions={testing_reload={setting='b'}}}
assert(tele.load_extension('testing_reload')==exports)
assert(calls==3 and table.concat(seen,',')=='a,a,b')
assert(select('#',cmd.load_command('testing_reload'))==0 and invoked==1 and calls==3)
local count=0
package.preload['telescope._extensions.testing_lazy']=function()
 return tele.register_extension{exports={open=function()invoked=invoked+1;return true end},setup=function()count=count+1 end}
end
assert(select('#',cmd.load_command('testing_lazy','open'))==0 and invoked==2 and count==1)
assert(tele.load_extension('testing_lazy')==reg.manager.testing_lazy and count==2)
print('PASS explicit extension reconfiguration, lazy/explicit setup counts, exported identity and zero command returns')
