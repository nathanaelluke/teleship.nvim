local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/helper.lua")
local a=vim.api
local b=require("telescope.builtin")
local root=vim.fn.tempname()
vim.fn.mkdir(root.."/doc","p")
vim.fn.writefile({"pure guide *ship-help-probe*","Example documentation"},root.."/doc/ship.txt")
vim.fn.writefile({"ship-help-probe\tship.txt\t/*ship-help-probe*"},root.."/doc/tags")
vim.opt.runtimepath:prepend(root)
local function selection(p)
  assert(type(p)=="table" and p.get_selection)
  assert(vim.wait(7500,function()return p:get_selection()~=nil end,5),"picker never selected any rows")
  return p:get_selection()
end
local p,err=open_active(b.help_tags,{default_text="ship-help-probe",previewer=false,initial_mode="normal"})
assert(p,err)
assert(p.prompt_title=="Help")
local e=selection(p)
assert(e.value=="ship-help-probe@en" and e.filename==root.."/doc/ship.txt",vim.inspect(e))
p:close()
local lazy=root.."/unloaded plugin"
vim.fn.mkdir(lazy.."/doc","p")
vim.fn.writefile({"*ship-help-probe* français","*ship-help-local* exemple"},lazy.."/doc/ship.frx")
vim.fn.writefile({"ship-help-probe\tship.frx\t/*ship-help-probe*","ship-help-local\tship.frx\t/*ship-help-local*"},lazy.."/doc/tags-fr")
local prev_lazy=package.loaded["lazy.core.util"]
package.loaded["lazy.core.util"]={get_unloaded_rtp=function(prefix) assert(prefix==""); return {lazy} end}
local old_lang=vim.o.helplang
vim.o.helplang="fr"
p=open_active(b.help_tags,{default_text="ship-help-probe",previewer=false,initial_mode="normal"})
e=selection(p)
assert(e.value=="ship-help-probe@fr" and e.filename==lazy.."/doc/ship.frx",vim.inspect(e))
p:close()
local source=require("telescope._editor_sources")
local fr=source.help({lang="fr",fallback=false})
assert(#fr==2 and fr[2].value=="ship-help-local@fr")
local none=source.help({lang="zz",fallback=false})
assert(#none==0)
vim.o.helplang=old_lang
package.loaded["lazy.core.util"]=prev_lazy
local action=require("telescope.actions")
for _,mode in ipairs({"vertical","tab"}) do
  if mode=="tab" then vim.cmd.tabnew() end
  local old_win=a.nvim_get_current_win()
  local tabs_before=#a.nvim_list_tabpages()
  local win_before=#a.nvim_tabpage_list_wins(0)
  p=open_active(b.help_tags,{default_text="ship-help-probe",previewer=false,initial_mode="normal"})
  local selected=selection(p)
  assert(selected.value=="ship-help-probe@en")
  action["select_"..mode](p.prompt_bufnr)
  assert(vim.bo.buftype=="help" and a.nvim_get_current_win()~=old_win)
  if mode=="tab" then
    assert(#a.nvim_list_tabpages()==tabs_before+1 and a.nvim_tabpage_get_number(0)==tabs_before+1)
    vim.cmd.tabclose()
    vim.cmd.tabclose()
  else
    assert(#a.nvim_tabpage_list_wins(0)==win_before+1)
    vim.cmd.close()
  end
end
p,err=open_active(b.planets,{default_text="earth",previewer=false,initial_mode="normal"})
assert(p,err)
e=selection(p)
assert(e.value=="earth" and e.filename:match("/earth$"),vim.inspect(e))
p:close()
p,err=open_active(b.man_pages,{man_cmd={"printf","widget (3) - library widget\nwidget (1) - command widget\n"},sections={"3"},previewer=false,initial_mode="normal"})
assert(p,err)
e=selection(p)
assert(e.value=="widget" and tostring(e.section)=="3",vim.inspect(e))
p:close()
-- Without sections, man_pages lists only section 1.
local man_opts={man_cmd={"sh","-c","printf 'widget (3) - library widget\\nwidget (1) - command %s\\n' \"$PATH\""},previewer=false,initial_mode="normal"}
p,err=open_active(b.man_pages,man_opts)
assert(p,err)
e=selection(p)
assert(e.value=="widget" and tostring(e.section)=="1",vim.inspect(e))
assert(e.description=="command "..vim.env.PATH,vim.inspect(e))
assert(vim.wait(2000,function() return p.manager:num_results()==1 end,5),"section filter")
p:close()
local ok,msg=pcall(b.man_pages,{sections="1"})
assert(not ok and tostring(msg):find("sections should be a list",1,true),tostring(msg))
-- Exercise both synchronous and paged tag files with the same records.
local records={
  "!_TAG_OUTPUT_MODE\tu-ctags\t//",
  "needle\\x3a1\tfile\\x20one\t/^\tneedle:1$/;\"\tkind:function\tline:37",
  "back\tfile\\x20one\t?^back$?;\"\tkind:v",
  "invalid\tfile\\x20one\t:call Bad()",
  "skip\tbad\\nfile\t42",
  "numeric\tfile\\x20one\t0009;\"\tkind:ignored",
  "combined\tfile\\x20one\t12;/^line$/;\"",
}
local tags=root.."/ctags"
for _,large in ipairs({false,true}) do
  local data=vim.deepcopy(records)
  if large then
    for i=1,5000 do data[#data+1]="symbol"..i.."\tfile\\x20one\t/^function f()$/;\"\tkind:f" end
  end
  vim.fn.writefile(data,tags,"b")
  p=open_active(b.tags,{ctags_file=tags,cwd=root,previewer=false,initial_mode="normal"})
  local count=large and 5004 or 4
  assert(vim.wait(5000,function()return p.manager:num_results()==count end,5),p.manager:num_results())
  local rows=p.finder.results
  local first=rows[1]
  assert(first.tag=="needle:1" and first.filename=="file one" and first.path==root.."/file one",vim.inspect(first))
  assert(first.kind=="function" and first.source_lnum==37 and first.scode=="needle:1$")
  assert(first.pattern=="^\tneedle:1$" and first.direction=="/" and first.ordinal=="file one: needle:1")
  assert(rows[2].direction=="?" and rows[2].path==first.path)
  assert(rows[3].lnum==9 and rows[3].kind==nil and rows[4].lnum==12)
  if large then assert(rows[count].tag=="symbol5000") end
  p:close()
end
-- The path cache must leave custom entries and explicit paths intact.
vim.fn.writefile({"first","second"},tags)
local custom={}
p=open_active(b.tags,{ctags_file=tags,cwd=root,previewer=false,initial_mode="normal",
  entry_maker=function(line)
    local row={ordinal=line,display=line,filename="shared"}
    if line=="second" then row.path="explicit" end
    custom[line]=row
    return row
  end})
assert(vim.wait(4000,function() return p.manager:num_results()==2 end,5))
assert(p.finder.results[1]==custom.first and custom.first.path==root.."/shared")
assert(p.finder.results[2]==custom.second and custom.second.path=="explicit")
p:close()
vim.opt.runtimepath:remove(root)
vim.fn.delete(root,"rf")
print("PASS: native help tags, planet assets, and asynchronous manual-page source")
