-- Test-only: run the same config operations in isolated original and Ship hosts.
local upstream,plenary=assert(vim.env.UPSTREAM_DIR),assert(vim.env.PLENARY_DIR)
local root=vim.fn.tempname()
local script=[=[
local reference=vim.env.PROBE_UPSTREAM
if reference then vim.opt.rtp:prepend(vim.env.PLENARY_DIR);vim.opt.rtp:prepend(reference) end
local previous_defaults={initial_mode="normal"}
local previous_pickers={find_files={hidden=true}}
_G._TelescopeConfigurationValues=previous_defaults
_G._TelescopeConfigurationPickers=previous_pickers
local c=require("telescope.config")
local obs={}
obs.preexisting = c.values==previous_defaults and c.pickers==previous_pickers
  and c.values.initial_mode=="normal" and c.pickers.find_files.hidden
  and c.values.prompt_title=="Prompt"
local source={one=91,two=92}
local ret=c.set_defaults(source,{one={50,"\n\t sample\n\t   value\n"}})
obs.initial={c.values.one,c.values.two or false,c.descriptions.one,ret.get('missing',50)}
obs.live=ret.get('one',0)
source.one=94
obs.updated=ret.get('one',0)
local value,err=pcall(c.set_defaults,nil,{three={33}})
obs.invalid=not value and tostring(err):find("Config values must always have a description",1,true)~=nil
obs.no_on_bad=c.values.three==nil
c.values.prompt_title=nil
c.set_defaults()
obs.restored=c.values.prompt_title
obs.aliases=rawequal(c.values,_G._TelescopeConfigurationValues) and rawequal(c.pickers,_G._TelescopeConfigurationPickers)
local history=c.values.history
c.set_defaults({history={limit=12}},{history={{limit=50,cycle_wrap=true},"Fixture history"}})
obs.history={c.values.history.limit,c.values.history.cycle_wrap,c.values.history.path==history.path}
if reference then vim.fn.writefile({vim.json.encode(obs)},vim.env.PROBE_RESULT) else _G.ship_config_probe=obs end
]=]
vim.fn.writefile(vim.split(script,"\n"),root..".lua")
local child=vim.system({vim.v.progpath,"--headless","--noplugin","-u","NONE","-i","NONE","-l",root..".lua"},{text=true,env={PROBE_UPSTREAM=upstream,PROBE_RESULT=root..".json"}}):wait(10000)
assert(child.code==0,child.stderr)
local wanted=vim.json.decode(table.concat(vim.fn.readfile(root..".json"),"\n"))
vim.fn.delete(root..".json")
assert(loadfile(root..".lua"))()
vim.fn.delete(root..".lua")
assert(vim.deep_equal(wanted,ship_config_probe),vim.inspect({wanted=wanted,actual=ship_config_probe}))
print("PASS: config schema scoping, exact custom documentation, callback reads, reset and global identities")
