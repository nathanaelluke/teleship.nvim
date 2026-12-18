-- Native public pickers integrated with native editor sources. No runtime glue.
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/helper.lua")
local a=vim.api
local b=require("telescope.builtin")
local root=vim.fn.tempname()
vim.fn.mkdir(root,"p")
vim.fn.writefile({"prefix needle","other"},root.."/target")
vim.fn.writefile({"second"},root.."/second")
a.nvim_cmd({cmd="edit",args={root.."/target"}},{})
local target=a.nvim_get_current_buf()
a.nvim_cmd({cmd="edit",args={root.."/second"}},{})
local function wait(p)
  assert(type(p)=="table" and type(p.get_selection)=="function",vim.inspect(p))
  assert(vim.wait(4000,function() return p:get_selection()~=nil end,5),"picker didn't produce a selected entry")
  return p:get_selection()
end
local p,err=open_active(b.buffers,{cwd=root,ignore_current_buffer=true,previewer=false,initial_mode="normal"})
assert(p,err)
local entry=wait(p)
assert(entry.bufnr==target and entry.value:find("target",1,true))
p:close()
p,err=open_active(b.current_buffer_fuzzy_find,{bufnr=target,default_text="needle",previewer=false,initial_mode="normal"})
assert(p,err)
entry=wait(p)
assert(entry.filename==root.."/target" and entry.lnum==1 and entry.text=="prefix needle",vim.inspect(entry))
p:close()
-- Filtered rows retain their original line and index, even across pages.
local scratch=a.nvim_create_buf(false,true)
local lines={"", "🙂", " "}
for i=4,1010 do lines[i]="line "..i end
lines[1000]=""
a.nvim_buf_set_lines(scratch,0,-1,false,lines)
p=open_active(b.current_buffer_fuzzy_find,{bufnr=scratch,skip_empty_lines=true,previewer=false,initial_mode="normal"})
assert(vim.wait(4000,function() return p.manager:num_results()==1008 end,5))
local rows=p.finder.results
assert(#rows==1008 and rows[1].ordinal=="🙂" and rows[2].text==" ")
assert(rows[999].index==1001 and rows[999].lnum==1001 and rows[999].text=="line 1001")
assert(rows[999].display==rows[1].display and rows[999].filename=="")
assert(p.finder.entry_maker({lnum=7,text="new"}).ordinal=="new")
p:close()
local calls=0
p=open_active(b.current_buffer_fuzzy_find,{bufnr=target,previewer=false,initial_mode="normal",
  entry_index={note=function(row) calls=calls+1 return row.text,true end}})
entry=wait(p)
assert(entry.note==entry.text and entry.note==entry.text and calls==1)
p:close()
p=open_active(b.current_buffer_fuzzy_find,{bufnr=target,previewer=false,initial_mode="normal",
  entry_maker=function(row)
    assert(row.bufnr==target and row.filename==root.."/target")
    if row.lnum==2 then return {display=row.text,ordinal=row.text,value=row} end
  end})
entry=wait(p)
assert(entry.index==2 and entry.value.text=="other")
p:close()
-- An extension wrapping new_table must still see all original source rows.
local finders=require("telescope.finders")
local new_table=finders.new_table
local seen
finders.new_table=function(opts)
  seen=opts.results
  return new_table(opts)
end
p=open_active(b.current_buffer_fuzzy_find,{bufnr=target,previewer=false,initial_mode="normal"})
finders.new_table=new_table
assert(#seen==2 and seen[2].bufnr==target and seen[2].text=="other")
p:close()
a.nvim_buf_delete(scratch,{force=true})
a.nvim_buf_create_user_command(0,"ShipEditorPicker",function()end,{nargs="?"})
p,err=open_active(b.commands,{default_text="ShipEditorPicker",previewer=false,initial_mode="normal"})
assert(p,err)
entry=wait(p)
assert(entry.value.name=="ShipEditorPicker" and entry.value.nargs=="?")
p:close()
vim.fn.histdel(":")
vim.fn.histadd(":","let g:ship_integrated_history = 42")
p,err=open_active(b.command_history,{filter_fn=function(x)return x:find("integrated",1,true)end,previewer=false,initial_mode="normal"})
assert(p,err)
entry=wait(p)
assert(entry.value=="let g:ship_integrated_history = 42" and vim.g.ship_integrated_history==nil)
p:close()
p,err=open_active(b.oldfiles,{cwd=root,default_text="target",previewer=false,initial_mode="normal"})
assert(p,err)
entry=wait(p)
assert(entry.path==root.."/target",vim.inspect(entry))
p:close()
-- A picker-specific binding must not hide unrelated global mappings.
require("telescope").setup({
  defaults={mappings={n={q=require("telescope.actions").close}}},
  pickers={buffers={mappings={i={["<C-d>"]="delete_buffer"}}}},
})
p=open_active(b.buffers,{previewer=false,initial_mode="normal"})
wait(p)
assert(vim.fn.maparg("<C-d>","i",false,true).desc=="telescope|delete_buffer")
assert(vim.fn.maparg("q","n",false,true).desc=="telescope|close")
a.nvim_feedkeys("q","x",false)
assert(not a.nvim_win_is_valid(p.prompt_win),"global q did not close the buffers picker")
vim.fn.delete(root,"rf")
print("PASS: canonical native buffers, buffer lines, commands, history, and oldfiles in real picker windows")
