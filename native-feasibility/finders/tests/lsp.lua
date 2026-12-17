-- Actual LSP JSON-RPC traffic through native API modules and native pickers.
local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
local path = root .. "/Ω test | #.lua"
vim.fn.writefile({"🙂 X"},path)
api.nvim_cmd({cmd="edit", args={path}, magic={file=false,bar=false}},{})
local buf = api.nvim_get_current_buf()
local fixture = assert(vim.env.LS_FIXTURE)
require("telescope").setup({defaults={history=false,initial_mode="normal"}})
local host = require("telescope._lsp_sources")
local internal = require("telescope.builtin.__lsp")
local id = assert(vim.lsp.start({name="ship-lsp-test",cmd={"python3",fixture},root_dir=root}))
local function test()
  assert(vim.wait(5000,function()
    local c=vim.lsp.get_client_by_id(id)
    return c and c.attached_buffers[buf] and c.initialized
  end,5),"local test fixture did not initialize")
  for _,kind in ipairs({"definitions","type_definitions","implementations","references","document_symbols",
                        "workspace_symbols","dynamic_workspace_symbols","incoming_calls","outgoing_calls"}) do
    local name = "lsp_" .. kind
    assert(debug.getinfo(host[name]).what=="C" and host[name]==internal[kind])
    if vim.env.TELESCOPE_NATIVE_AGGREGATE then
      assert(debug.getinfo(require("telescope.builtin")[name]).what=="C", "missing public builtin "..name)
    end
    local s = host[name]({initial_mode="normal",previewer=false,jump_type="never",include_current_line=true})
    assert(vim.wait(4000,function() return s.complete_gen==s.generation or s.error end,3), name.." timeout "..vim.inspect(s.error))
    assert(not s.error, name.." failure "..vim.inspect(s.error))
    assert(#s.items==1 and s.items[1].lnum==1 and s.items[1].col==6,name..": wrong offset or duplicate "..vim.inspect(s.items))
    assert(s.picker and s.picker.prompt_bufnr and api.nvim_buf_is_valid(s.picker.prompt_bufnr), name.." no live picker")
    local p=s.picker
    assert(vim.wait(2000,function() return p.error or p:get_selection() end,3),name.." no current selection")
    assert(p:get_selection().lnum == 1 and p:get_selection().col == 6, name.." selection "..vim.inspect(p:get_selection()))
    p:close()
    assert(api.nvim_get_current_buf()==buf)
  end
  local misses=host.lsp_references({jump_type="never"})
  assert(vim.wait(4000,function() return misses.complete_gen end,3) and #misses.items==0, "current line should be omitted")
  local filtered=host.lsp_document_symbols({symbols={"Class"}})
  assert(vim.wait(4000,function() return filtered.complete_gen end,3) and #filtered.items==0)
  local custom=host.lsp_workspace_symbols({symbols="Function",previewer=false,entry_maker=function(item)
    return {value=item.text,ordinal="example",display="from custom mapper"}
  end})
  assert(vim.wait(4000,function()return custom.complete_gen end,3), "custom mapper did not complete")
  assert(custom.picker:get_selection().display=="from custom mapper")
  custom.picker:close()
  api.nvim_win_set_cursor(0,{1,0})
  local single=host.lsp_definitions({jump_type="vsplit"})
  assert(vim.wait(4000,function() return single.closed or single.error end,3) and not single.error, vim.inspect(single.error))
  assert(#api.nvim_tabpage_list_wins(0)==2 and api.nvim_win_get_cursor(0)[2]==5)
end
local ok, err=xpcall(test,debug.traceback)
-- The deprecated stop_client warns during headless shutdown. On Neovim
-- 0.12 that can race an outstanding server exit after a screen resize.
local client=vim.lsp.get_client_by_id(id)
if client then
  client:stop(true)
  assert(vim.wait(3000,function() return not vim.lsp.get_client_by_id(id) end,5),"server did not exit")
end
vim.fn.delete(root,"rf")
assert(ok,err)
print("PASS: native nine LSP sources via Neovim JSON-RPC, native picker UI, UTF-16, dedup, filters, custom entry and escaped direct jump")
