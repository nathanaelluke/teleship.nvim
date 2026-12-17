-- Per-client encodings, cross-file symbols, custom options, cancellation and
-- hierarchy choice through independent LSP connections with separate IDs.
local api=vim.api
local base=vim.fn.tempname()
vim.fn.mkdir(base,"p")
local path, target=base.."/start.lua",base.."/other [T] | # % µ.lua"
vim.fn.writefile({"🙂 a","π b"},path)
vim.fn.writefile({"α🙂界 abc"},target)
api.nvim_cmd({cmd="edit",args={path},magic={file=false,bar=false}},{})
local src, win=api.nvim_get_current_buf(),api.nvim_get_current_win()
api.nvim_win_set_cursor(win,{1,5})
local fixture=vim.fn.fnamemodify(arg[0],":p:h").."/lsp-probe.py"
require("telescope").setup({ defaults={history=false,initial_mode="normal",file_ignore_patterns={"neverenabled"}} })
local host=require("telescope._lsp_sources")
local clients, notes, current={}, {}, nil
local notify=vim.notify
vim.notify=function(msg) notes[#notes+1]=msg end
local function close(s)
  s=s or current
  if s and s.picker and not s.picker.closed then s.picker:close() end
  if s then s:cancel() end
  current=nil
  assert(api.nvim_get_current_buf()==src, "source changed")
end
local function await(s)
  assert(vim.wait(5000,function()return s.complete_gen and s.complete_gen==s.generation end,3),"LSP timeout: "..vim.inspect(s.error))
  return s
end
local function run(op, opts)
  local spec=vim.tbl_extend("force",{initial_mode="normal",previewer=false,jump_type="never",
     include_current_line=true,sorting_strategy="ascending"},opts or {})
  current = host["lsp_"..op](spec)
  local s=await(current)
  assert(not s.error,op..": "..vim.inspect(s.error))
  if #s.items>0 and spec.jump_type=="never" then
    assert(s.picker and s.picker._complete and s.picker:get_selection(),op.." missing rendered picker")
    local text=table.concat(api.nvim_buf_get_lines(s.picker.results_bufnr,0,-1,false),"\n")
    assert(text:match("%S"),op..": blank results")
  end
  return s
end
local function test()
  local none=run("references")
  assert(none.closed and #none.items==0 and table.concat(notes," "):find("no client attached"))
  for _, encoding in ipairs({"utf-8","utf-16","utf-32"}) do
    local caps=vim.lsp.protocol.make_client_capabilities()
    caps.general.positionEncodings={encoding}
    local id=assert(vim.lsp.start({name="probe-"..encoding,cmd={"python3",fixture,encoding,target},root_dir=base,
        capabilities=caps,offset_encoding=encoding}))
    local client=assert(vim.lsp.get_client_by_id(id))
    clients[#clients+1]=client
    assert(vim.wait(5000,function()return client.initialized and client.attached_buffers[src] end,3))
    assert(client.offset_encoding==encoding)
  end
  local unsupported=run("implementations")
  assert(#unsupported.items==0 and table.concat(notes," "):find("server does not support"))
  local s=run("references")
  assert(#s.items==2, "expected two deduplicated cross-file references")
  close(s)
  s=run("references",{include_declaration=false})
  assert(#s.items==1 and s.items[1].filename==target and s.items[1].col==11)
  close(s)
  local cfg=require("telescope.config").values
  cfg.file_ignore_patterns={"other %["}
  s=run("references")
  assert(#s.items==1 and s.items[1].filename==path and s.items[1].col==6)
  close(s)
  s=run("references",{file_ignore_patterns=false})
  assert(#s.items==2)
  close(s)
  cfg.file_ignore_patterns={}
  s=run("document_symbols",{symbols={"Method"}})
  assert(#s.items==2 and s.items[1].text=="[Method] First" and s.items[2].col==4)
  close(s)
  s=run("workspace_symbols",{query="external",prompt_title="My symbols",symbols="Function"})
  assert(#s.items==1 and s.items[1].filename==target and s.items[1].col==11)
  assert(s.picker.prompt_title=="My symbols" and s.picker:get_selection().symbol_name=="external")
  close(s)
  s=run("definitions")
  local to_fname=vim.uri and vim.uri.to_fname or vim.uri_to_fname
  assert(#s.items==1 and to_fname(s.items[1].user_data.targetUri)==target and s.items[1].col==11)
  close(s)
  for _,op in ipairs({"incoming_calls","outgoing_calls"}) do
    local selections=0
    s=run(op,{select_hierarchy_item=function(items)
      assert(items[2].detail=="method two")
      selections=selections+1
      return 2
    end})
    assert(selections==3 and #s.items==2 and s.items[1].text=="two" and s.items[2].col==4)
    close(s)
    s=run(op,{select_hierarchy_item=function() return nil end})
    assert(#s.items==0 and s.closed)
  end
  s=run("dynamic_workspace_symbols",{default_text="initial"})
  s.picker:set_prompt("stale")
  s.picker:set_prompt("fresh")
  await(s)
  assert(#s.items==1 and s.items[1].text=="[Function] fresh" and s.picker:get_selection().symbol_name=="fresh")
  s.picker:set_prompt("error")
  await(s)
  assert(s.error and s.error.message=="demonstration failure")
  s.picker:set_prompt("recovery")
  await(s)
  assert(not s.error and s.picker:get_selection().symbol_name=="recovery","failed request poisoned successor")
  s.picker:set_prompt("stale")
  close(s)
  assert(not s._active and s.closed)
  local cancelled=host.lsp_workspace_symbols({query="stale",previewer=false})
  cancelled:cancel()
  s=run("workspace_symbols",{query="probe"})
  assert(cancelled.closed and not cancelled.picker and not cancelled._active)
  close(s)
  for _,mode in ipairs({"vsplit","split","tab","tab drop"}) do
    local before=#api.nvim_tabpage_list_wins(0)
    s=run("definitions",{jump_type=mode})
    assert(s.closed and api.nvim_buf_get_name(0)==target and api.nvim_win_get_cursor(0)[2]==10,mode.." jump failed")
    if mode=="tab" or mode=="tab drop" then
      assert(#api.nvim_list_tabpages()==2,mode.." did not open tab")
      vim.cmd.tabclose()
    else
      assert(#api.nvim_tabpage_list_wins(0)==before+1)
      vim.cmd.close()
    end
    assert(api.nvim_get_current_buf()==src)
  end
end
local ok,err=xpcall(test,debug.traceback)
if current and current.picker and not current.picker.closed then current.picker:close() end
for _,c in ipairs(clients) do c:stop(true) end
vim.notify=notify
vim.fn.delete(base,"rf")
assert(ok,tostring(err).."\n"..vim.inspect(notes))
print("PASS: three encoding clients, cross-file symbols, nested symbols, LocationLink, hierarchy options, stale requests, recovery and special-character file jumps")
