-- Full public wrapper, configured picker, native layouts, actions, callbacks
-- and rendered text. Requires only the compiled standalone plugin.
local api=vim.api
vim.o.columns=140; vim.o.lines=46
local base=vim.fn.tempname()
vim.fn.mkdir(base,"p")
local path, target=base.."/origin.lua",base.."/other.lua"
vim.fn.writefile({"🙂 a","π b"},path)
vim.fn.writefile({"α🙂界 abc"},target)
api.nvim_cmd({cmd="edit",args={path}},{})
local src,win=api.nvim_get_current_buf(),api.nvim_get_current_win()
api.nvim_win_set_cursor(win,{1,5})
local fixture=vim.fn.fnamemodify(arg[0],":p:h").."/lsp-probe.py"
local attached, complete, selected={},{},nil
local function add(name,buf) attached[#attached+1]={name,buf} end
require("telescope").setup({
  defaults={ history=false, initial_mode="normal", sorting_strategy="descending" },
  pickers={
    lsp_references={theme="dropdown", previewer=false, include_current_line=true, include_declaration=false,
      jump_type="never", prompt_title="Configured", prompt_prefix="go: ", show_line=false,
      path_display={"hidden"}, mappings={n={["<F8>"]=function(buf) add("configured-map",buf) end}},
      attach_mappings=function(buf,map)
        add("configured",buf)
        map("n","<F7>",function(b) add("configured-handler",b) end)
        return true
      end},
    lsp_document_symbols={theme="ivy",show_line=true,symbol_width=16,symbol_type_width=9,previewer=false,
      symbol_highlights={Class="Comment",Method="String"},symbols={"Class","Method"}},
    lsp_workspace_symbols={query="MySymbol",fname_width=15,symbol_width=18,previewer=false},
    lsp_dynamic_workspace_symbols={theme="cursor",default_text="initial",previewer=false},
  },
})
local host=require("telescope.builtin")
assert(host.lsp_references~=require("telescope._lsp_sources").lsp_references,"public method not wrapped")
local id=assert(vim.lsp.start({name="options",cmd={"python3",fixture,"utf-16",target},root_dir=base}))
local function wait(f,label) assert(vim.wait(5000,f,3),label or "timeout") end
local function ready(...)
  assert(select("#",...)==0,"public LSP exposed a private request session")
  local p
  wait(function()
    local b=api.nvim_get_current_buf()
    if b==src then return false end
    p=require("telescope.actions.state").get_current_picker(b)
    return p and (p.error or (p._complete and p:get_selection()))
  end,"LSP picker did not produce a selection")
  assert(not p.error,vim.inspect(p.error))
  return p
end
local function text(p)
  return table.concat(api.nvim_buf_get_lines(p.results_bufnr,0,-1,false),"\n")
end
local function runmap(p,key)
  for _,m in ipairs(api.nvim_buf_get_keymap(p.prompt_bufnr,"n")) do
    if m.lhs==key then assert(m.callback,key.." missing callback");m.callback();return end
  end
  error("missing normal mapping "..key)
end
local function client_ready()
  local c=vim.lsp.get_client_by_id(id)
  return c and c.initialized and c.attached_buffers[src]
end
local function test()
  wait(client_ready,"fixture failed")
  local opts={
    prompt_title="Direct override", entry_prefix="->", selection_caret="**",
    attach_mappings=function(buf,map)
      add("direct",buf)
      map("n","<F9>",function(b) add("direct-map",b) end)
      return true
    end,
    on_complete=function(p) complete[#complete+1]=p end,
    on_select=function(e,q,p,cmd) selected={e,q,p,cmd} end,
  }
  local p=ready(host.lsp_references(opts))
  assert(opts.winnr==win and opts.bufnr==src)
  assert(p.prompt_title=="Direct override" and p.prompt_prefix=="go: " and p.layout_strategy=="center")
  assert(p.sorting_strategy=="ascending" and not p.preview_win)
  assert(p.manager:num_results()==1 and p:get_selection().filename==target)
  assert(complete[1]==p and #complete==1)
  assert(vim.deep_equal(attached,{{"configured",p.prompt_bufnr},{"direct",p.prompt_bufnr}}),vim.inspect(attached))
  runmap(p,"<F7>");runmap(p,"<F8>");runmap(p,"<F9>")
  assert(attached[3][1]=="configured-handler" and attached[4][1]=="configured-map" and attached[5][1]=="direct-map")
  local visible=text(p)
  assert(visible:match("1:%s*11") and not visible:find("abc") and not visible:find("other.lua"),visible)
  local entry=p:get_selection()
  require("telescope.actions").select_default(p.prompt_bufnr)
  assert(selected and selected[1]==entry and selected[3]==p and selected[4]=="edit")
  assert(p.closed and api.nvim_get_current_buf()==src)
  p=ready(host.lsp_document_symbols())
  local doc=text(p)
  assert(p.layout_strategy=="bottom_pane" and doc:find("Parent") and doc:find("Child") and doc:find("π b"),doc)
  assert(not doc:find("origin.lua"))
  p:set_prompt(":method:")
  local method=text(p)
  assert(method:find("Child") and method:find("First") and not method:find("Parent"),method)
  assert(p.sorter.tags.Method and p.sorter.tags.Class)
  local marks=api.nvim_buf_get_extmarks(p.results_bufnr,-1,0,-1,{details=true})
  local marked=false
  for _,m in ipairs(marks) do if m[4].hl_group=="String" then marked=true end end
  assert(marked,"symbol_highlights was not applied: "..vim.inspect(marks))
  p:close()
  for _,value in ipairs({false,true}) do
    p=ready(host.lsp_workspace_symbols(value and {ignore_filename=true} or {}))
    assert(p.ignore_filename==value,"workspace filename flag default or override lost")
    assert(text(p):find("MySymbol") and p:get_selection().symbol_name=="MySymbol")
    p:close()
  end
  p=ready(host.lsp_dynamic_workspace_symbols())
  assert(p.layout_strategy=="cursor" and p:get_selection().symbol_name=="initial")
  local found=false
  for _,m in ipairs(api.nvim_buf_get_keymap(p.prompt_bufnr,"i")) do
    if m.lhs:lower()=="<c-space>" or m.lhs=="<Nul>" then found=true end
  end
  assert(found,"missing dynamic refine mapping")
  p:set_prompt("successor")
  wait(function()return p._complete and text(p):find("successor")end,"dynamic result did not refresh")
  assert(text(p):find("successor") and not text(p):find("initial"))
  require("telescope.actions.generate").refine(p.prompt_bufnr,{prompt_to_prefix=true, push_history=false})
  assert(p.prompt_prefix:find("successor") and p:get_selection().symbol_name=="successor")
  p:close()
  assert(api.nvim_get_current_win()==win and api.nvim_get_current_buf()==src)
end
local ok,err=xpcall(test,debug.traceback)
-- The deprecated stop_client warns during headless shutdown. On Neovim
-- 0.12 that can race an outstanding server exit after a screen resize.
local client=vim.lsp.get_client_by_id(id)
if client then
  client:stop(true)
  assert(vim.wait(3000,function() return not vim.lsp.get_client_by_id(id) end,5),"server did not exit")
end
vim.fn.delete(base,"rf")
assert(ok,err)
print("PASS: public native LSP theme and option layering, attach order, mappings, highlights, selection, dynamic refine and rendered source text")
