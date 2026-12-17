local function active(...)
  if not vim.env.INTEGRATED_TAGS then return ... end
  assert(select("#",...)==0,"builtin leaked a picker result")
  return require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf())
end
-- Exercise real native picker windows rather than an intercepted .new call.
local api=vim.api
local temp=vim.fn.tempname()
vim.fn.mkdir(temp,"p")
local path=temp.."/a | b.lua"
local source={"local value = 1","function go(arg)","  print(arg)","end","local example = 2"}
vim.fn.writefile(source,path)
vim.fn.writefile({
  'go\ta | b.lua\t/^function go(arg)$/;"\tkind:function\tline:2',
  'print\ta | b.lua\t/^  print(arg)$/;"\tkind:function',
  'example\ta | b.lua\t5',
},temp.."/tags")
api.nvim_cmd({cmd="edit",args={path},magic={file=false,bar=false}}, {})
vim.bo.filetype="lua"
vim.o.columns, vim.o.lines=164,54
local buf,origin=api.nvim_get_current_buf(),api.nvim_get_current_win()
local telescope=require("telescope")
telescope.setup({defaults={initial_mode="normal"}})
local t=vim.env.INTEGRATED_TAGS and require("telescope.builtin") or require("telescope._builtin_options").wrap(require("test_tags"))
local attach
if not vim.env.ACTION_TAGS then attach=function() return false end end
local function open(name,extra)
  local opts=vim.tbl_extend("force",{initial_mode="normal",previewer=false,attach_mappings=attach,sorting_strategy="ascending",cwd=temp},extra or {})
  local p=assert(active(t[name](opts)),"no picker for "..name)
  assert(not p.closed and p.prompt_bufnr and api.nvim_buf_is_valid(p.prompt_bufnr))
  assert(vim.wait(10000,function() return p._complete and p:get_selection()~=nil end,3),name.." never completed")
  assert(not p.error,p.error)
  if vim.env.ACTION_TAGS and opts.previewer==false and (name=="tags" or name=="current_buffer_tags" or name=="treesitter") then
    assert(type(p.hidden_previewer)=="table" and not p.previewer and not p.preview_win)
    assert(p.preview_title==(name=="treesitter" and "Grep Preview" or "Tags Preview"))
    local toggle=require("telescope.actions.layout").toggle_preview
    toggle(p.prompt_bufnr)
    assert(p.previewer and p.preview_win and api.nvim_win_is_valid(p.preview_win),name.." hidden preview did not open")
    toggle(p.prompt_bufnr)
    assert(p.hidden_previewer and not p.previewer,name.." preview did not close")
  end
  return p
end
local function choose(p,field,expected)
  local selected=assert(p:get_selection(),"empty: "..vim.inspect(p.stats))
  assert(selected[field]==expected,vim.inspect(selected))
  if vim.env.ACTION_TAGS then
    require("telescope.actions").select_default(p.prompt_bufnr)
  else
    p:close()
    p.on_select(selected,"",p,"edit")
  end
  assert(p.closed and api.nvim_get_current_win()==origin,"did not restore window")
end
local function test()
  local c=open("current_buffer_tags",{ctags_file="tags",only_sort_tags=true,default_text="print"})
  choose(c,"tag","print")
  assert(api.nvim_win_get_cursor(0)[1]==3)
  local p=open("tags",{ctags_file="tags",previewer=true})
  assert(p:get_selection().tag=="go")
  p:set_prompt("example")
  assert(vim.wait(1000,function() return p:get_selection() and p:get_selection().tag=="example" end,2))
  choose(p,"tag","example")
  assert(api.nvim_win_get_cursor(0)[1]==5)
  local ts=open("treesitter",{default_text=":function:go"})
  choose(ts,"text","go")
  assert(vim.deep_equal(api.nvim_win_get_cursor(0),{2,9}))
  if vim.env.ACTION_TAGS then
    local actions=require("telescope.actions")
    for _,name in ipairs({"tags","treesitter"}) do
      for _,action in ipairs({"select_vertical","select_horizontal","select_tab","select_drop","select_tab_drop"}) do
        local options=name=="tags" and {ctags_file="tags",only_sort_tags=true,default_text="go"} or {default_text=":function:go"}
        local sample=open(name, options)
        actions[action](sample.prompt_bufnr)
        assert(sample.closed and api.nvim_buf_get_name(0)==path, name.." "..action..": "..api.nvim_buf_get_name(0))
        assert(vim.deep_equal(api.nvim_win_get_cursor(0),{2,name=="tags" and 0 or 9}),name.." "..action)
        if action:find("drop") then
          assert(api.nvim_get_current_win()==origin)
        else
          assert(api.nvim_get_current_win()~=origin)
          vim.cmd.close()
        end
        assert(api.nvim_get_current_win()==origin and #api.nvim_list_wins()==1)
      end
    end
    vim.cmd.vnew()
    local target=api.nvim_get_current_win()
    api.nvim_set_current_win(origin)
    local n, selected=0
    local function get_window(picker,entry)
      n,selected=n+1,entry
      return target
    end
    local before=vim.fn.gettagstack(origin).length
    local pane=open("tags",{ctags_file="tags",default_text="example",get_selection_window=get_window,push_tagstack_on_edit=true})
    local entry=pane:get_selection()
    actions.select_default(pane.prompt_bufnr)
    assert(n==1 and selected==entry)
    assert(api.nvim_get_current_win()==target and api.nvim_win_get_cursor(0)[1]==5)
    assert(vim.fn.gettagstack(origin).length==before+1)
    vim.cmd.close()
  end
  vim.fn.writefile({'[["★","star"],["😀","grin"]]'},temp.."/probe-symbols.json")
  api.nvim_win_set_cursor(0,{1,0})
  local n, target=0,nil
  vim.cmd.vnew()
  target=api.nvim_get_current_win()
  api.nvim_set_current_win(origin)
  local function destination() n=n+1; return target end
  local syms=open("symbols",{symbol_path=temp,sources={"probe%-symbols"},default_text="grin",get_selection_window=destination})
  choose(syms,"ordinal","😀 grin")
  assert(vim.wait(1000,function() return api.nvim_buf_get_lines(buf,0,1,false)[1]=="l😀ocal value = 1" end,2))
  local types=open("filetypes",{default_text="markdown",get_selection_window=destination})
  choose(types,"value","markdown")
  assert(vim.bo[buf].filetype=="markdown" and n==0)
  api.nvim_win_close(target,true)
  local bulk={"!_TAG_COMMENT\tvalue\t"..("x"):rep(150000)}
  local total=vim.env.SHIP_GC and 128 or 1800
  for i=1,total do bulk[#bulk+1]="key"..i.."\ta | b.lua\t1" end
  vim.fn.writefile(bulk,temp.."/bulk")
  local cancelled=assert(active(t.tags({ctags_file=temp.."/bulk",previewer=false,initial_mode="normal",attach_mappings=attach})))
  cancelled:close()
  assert(cancelled.closed)
  local many=open("tags",{ctags_file="bulk",default_text="key77"})
  assert(#many.finder.results==total)
  assert(many:get_selection().tag=="key77",vim.inspect(many:get_selection()))
  many:close()
  assert(api.nvim_get_current_buf()==buf and #api.nvim_list_wins()==1)
end
local ok,err=xpcall(test,debug.traceback)
vim.fn.delete(temp,"rf")
assert(ok,err)
print("PASS: native tags, current buffer tags, treesitter, symbols and filetypes with real picker windows, prompt filtering and streaming")
