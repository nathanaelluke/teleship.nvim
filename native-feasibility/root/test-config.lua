-- Assertion-only Lua caller for the native public API.
local t=require("telescope")
local config=require("telescope.config")
local values=config.values
assert(debug.getinfo(t.setup,"S").what=="C" and debug.getinfo(config.set_defaults,"S").what=="C")
assert(values.layout_strategy=="horizontal" and values.sorting_strategy=="descending")
assert(values.layout_config.horizontal.preview_cutoff==120)
local called
package.preload["telescope._extensions.ship_probe"]=function()
  return t.register_extension({setup=function(opts) called=opts.data end,exports={answer=function()return 42 end}})
end
t.setup({defaults={layout_strategy="vertical",wrap_results=true},pickers={find_files={hidden=true}},extensions={ship_probe={data="green"}}})
assert(rawequal(values,config.values) and values.layout_strategy=="vertical" and values.wrap_results)
assert(config.pickers.find_files.hidden)
assert(t.load_extension("ship_probe").answer()==42 and called=="green")
assert(t.extensions.ship_probe.answer()==42)
assert(type(values.file_sorter({}).score)=="function")
local merged=config.resolve_table_opts({a=true,b=false},{a=false,b=true,c=42})
assert(merged.a and not merged.b and merged.c==42)
assert(config.resolve_table_opts(false,{a=true})==false)
print("PASS: native config defaults, table identity, sorter factory and registered extension setup")

assert(#require("telescope.config").descriptions_order == 42)
assert(require("telescope.config").descriptions.sorting_strategy:find("ascending",1,true))
local config=require("telescope.config")
local sample={}
assert(rawequal(config.resolve_table_opts(nil,sample),sample))
assert(not rawequal(config.smarter_depth_2_extend({},sample),sample))
local set=config.set_defaults({selection_caret="->"})
assert(set.get("selection_caret","unused")=="->")
assert(set.get("unknown_option_for_regression",64)==64)
assert(type(set.get("layout_config",{horizontal={anchor="NW"}}))=="table")
print("PASS: stock configuration metadata, returned getter and table resolution identity")
