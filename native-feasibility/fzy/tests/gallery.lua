local function active(...)
  if not vim.env.INTEGRATED_TAGS then return ... end
  assert(select("#",...)==0,"builtin leaked a picker result")
  return require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
end
local a=vim.api
vim.o.columns,vim.o.lines=156,55
local telescope=require("telescope")
telescope.setup({defaults={initial_mode="normal"},pickers={builtin={configured=true}}})
local builtins=require("telescope.builtin")
local builtin=vim.env.INTEGRATED_TAGS and builtins.builtin or require("telescope._builtin_options").wrap(require("test_tags")).builtin
assert(debug.getinfo(builtin).what=="C")
local origin,buf=a.nvim_get_current_win(),a.nvim_get_current_buf()
local calls={}
local redirects=0
local function destination() redirects=redirects+1; return origin end
local function record(name)
  return function(opts) calls[#calls+1]={name=name,options=opts,win=a.nvim_get_current_win()} end
end
local alpha=record("alpha")
builtins.zzcatalog_alpha=alpha
package.preload["telescope._extensions.gallery-test"]=function()
  return telescope.register_extension({exports={zzcatalog_omega=record("omega"), _private=record("secret"),not_a_callback=3}})
end
local ext=telescope.load_extension("gallery-test")
local function open(label,include,defaults,preview)
  local options={default_text=label,sorting_strategy="ascending",include_extensions=include,
    use_default_opts=defaults,token=alpha,initial_mode="normal",previewer=preview,get_selection_window=destination}
  local p=assert(active(builtin(options)))
  assert(vim.wait(3000,function()return p:get_selection()~=nil end,2))
  assert(p.prompt_title==(include and "Telescope Pickers" or "Telescope Builtin"))
  assert(p.configured)
  if vim.env.INTEGRATED_TAGS and not preview then
    assert(type(p.hidden_previewer)=="table" and p.preview_title=="Grep Preview")
    local toggle=require("telescope.actions.layout").toggle_preview
    toggle(p.prompt_bufnr)
    assert(p.previewer and p.preview_win and a.nvim_win_is_valid(p.preview_win))
    toggle(p.prompt_bufnr)
    assert(p.hidden_previewer and not p.previewer)
  end
  local prev=""
  for _,row in ipairs(p.entries) do
    assert(row.text==row.ordinal and row.value.text==row.text and row.display==row.text)
    assert(not row.text:find("_private",1,true) and not row.text:find("not_a_callback",1,true))
    assert(row.text>=prev,prev.." > "..row.text)
    if not include then assert(not row.text:find(" : ",1,true)) end
    if row.text=="zzcatalog_alpha" then
      assert(row.callback==alpha and row.filename:find("gallery.lua",1,true),vim.inspect(row))
    end
    if row.text=="tags" then assert(not row.filename,tostring(row.filename)) end
    prev=row.text
  end
  local selected=assert(p:get_selection())
  assert(selected.text==label,vim.inspect(selected))
  if include then ext.zzcatalog_omega=record("changed") end
  local n=#calls
  require("telescope.actions").select_default(p.prompt_bufnr)
  assert(p.closed)
  assert(vim.wait(3000,function() return #calls>n end,2))
  local call=calls[#calls]
  assert(call.win==origin)
  assert(call.name==(include and "omega" or "alpha"),vim.inspect(call))
  if defaults then assert(call.options==nil)
  else
    assert(call.options.configured and call.options.token==alpha)
    assert(call.options.get_selection_window==destination)
    assert(call.options.bufnr==buf and call.options.winnr==origin)
    assert(call.options.include_extensions==nil)
  end
  assert(options.include_extensions==include and options.bufnr==buf and options.winnr==origin and redirects==0)
end
open("zzcatalog_alpha",false,false,false)
open("gallery-test : zzcatalog_omega",true,false,true)
ext.zzcatalog_omega=record("omega")
open("gallery-test : zzcatalog_omega",true,true,false)
if vim.env.INTEGRATED_TAGS then
  -- Exercise the real Ex command, mappings, extension registration,
  -- completion and scheduled selection callback, not the function alone.
  local function current()
    local p=require("telescope.actions.state").get_current_picker(a.nvim_get_current_buf())
    assert(p and vim.wait(3000,function() return p:get_selection()~=nil end,2))
    return p
  end
  vim.cmd("Telescope")
  local plain=current()
  assert(plain.prompt_title=="Telescope Builtin")
  plain:close()
  ext.zzcatalog_omega=record("via_command")
  assert(vim.tbl_contains(vim.fn.getcompletion("Telescope gall","cmdline"),"gallery-test"))
  vim.cmd([[Telescope builtin include_extensions=true default_text="gallery-test : zzcatalog_omega" token="A | B" previewer=false]])
  local panel=current()
  assert(panel.prompt_title=="Telescope Pickers")
  assert(panel:get_selection().text=="gallery-test : zzcatalog_omega")
  local before=#calls
  a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
  assert(vim.wait(3000,function() return #calls>before end,2))
  assert(panel.closed and calls[#calls].name=="via_command")
  assert(calls[#calls].options.token=="A | B" and calls[#calls].win==origin)
end
assert(#a.nvim_list_wins()==1)
print("PASS: native gallery, sorted rows, filtering, callback identity, source filename, setup/default forwarding and extension dispatch")
