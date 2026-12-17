-- Production-server integration. CLANGD and PYRIGHT_LANGSERVER are optional
-- executable paths. Use isolated source roots, no global editor config or
-- project settings, and no mock RPC, recorded responses or upstream runtime.
local api = vim.api
require("telescope").setup({ defaults = { history = false, initial_mode = "normal" } })
local host = require "telescope._lsp_sources"
local live
local function close()
  if live then
    if live.picker and not live.picker.closed then live.picker:close() end
    live:cancel()
    live = nil
  end
end
local clangd, pyright = vim.env.CLANGD, vim.env.PYRIGHT_LANGSERVER
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
local clients, servers, sent, invalid = {}, {}, 0, 0
local function wait(label, predicate)
  assert(vim.wait(12000, predicate, 3), label .. " timed out")
end
local function eq(actual, expected, label)
  assert(vim.deep_equal(actual, expected), label .. ": " .. vim.inspect(actual) .. ", wanted " .. vim.inspect(expected))
end

local function open_source(ext, ft, lines)
  local dir = root .. "/" .. ft
  vim.fn.mkdir(dir, "p")
  local file = dir .. "/probe." .. ext
  vim.fn.writefile(lines, file)
  api.nvim_cmd({ cmd = "edit", args = { file } }, {})
  vim.bo.filetype = ft
  local buf = api.nvim_get_current_buf()
  local function launch(name, cmd, settings, encoding)
    local caps = vim.lsp.protocol.make_client_capabilities()
    if encoding then caps.general.positionEncodings = { encoding } end
    local id = assert(vim.lsp.start({
      name = name, cmd = cmd, root_dir = dir, cmd_cwd = dir, settings = settings, capabilities = caps,
      offset_encoding = encoding,
    }))
    local c = assert(vim.lsp.get_client_by_id(id))
    clients[#clients + 1] = c
    wait(name .. " initialize", function() return c.initialized and c.attached_buffers[buf] end)
    if encoding then eq(c.offset_encoding, encoding, name .. " negotiated encoding") end
    -- A probe for incorrect cancellation of a completed request. Preserve
    -- Neovim's real transport and invoke the original in all cases.
    local cancel = c.cancel_request
    c.cancel_request = function(client, req)
      sent = sent + 1
      if not client.requests[req] or client.requests[req].type ~= "pending" then invalid = invalid + 1 end
      return cancel(client, req)
    end
    local doc, err = c:request_sync("textDocument/documentSymbol", {
      textDocument = { uri = (vim.uri and vim.uri.from_buf or vim.uri_from_bufnr)(buf) },
    }, 12000, buf)
    assert(doc and doc.result and #doc.result > 0, name .. " did not parse fixture: " .. vim.inspect(err or doc))
    return c
  end
  local function move(line, word)
    assert(api.nvim_get_current_buf() == buf, "lost source window")
    api.nvim_win_set_cursor(0, { line, assert(lines[line]:find(word, 1, true)) - 1 })
  end
  local function show(name, line, word, options)
    move(line, word)
    local opts = vim.tbl_extend("force", {
      initial_mode = "normal", previewer = false, sorting_strategy = "ascending", jump_type = "never",
      cache_picker = false,
    }, options or {})
    local picker = host["lsp_" .. name](opts)
    live = picker
    wait(name, function() return picker.error or (picker.complete_gen and picker.complete_gen == picker.generation) end)
    assert(not picker.error, name .. ": " .. vim.inspect(picker.error))
    local p = assert(picker.picker, name .. ": no picker, " .. vim.inspect(picker.items))
    assert(api.nvim_buf_is_valid(p.prompt_bufnr) and api.nvim_buf_is_valid(p.results_bufnr))
    assert(p._complete and not p.error and p:get_selection(),name .. ": " .. vim.inspect(p.error))
    assert(#api.nvim_buf_get_lines(p.results_bufnr,0,-1,false)>0,name .. " not rendered")
    return picker
  end
  local function locations(name, line, word, expected, opts)
    local s = show(name, line, word, opts)
    local coords = {}
    for _, item in ipairs(s.items) do
      eq(item.filename, file, "wrong source for " .. name)
      coords[#coords + 1] = ("%d:%d"):format(item.lnum, item.col - 1)
    end
    table.sort(coords)
    table.sort(expected)
    eq(coords, expected, name)
    close()
  end
  return dir, launch, move, show, locations
end

local function test_clangd()
  -- A six-byte unique type keeps exact column oracles and avoids matches
  -- on system headers such as std::chi_squared_distribution. clangd may
  -- populate that standard-library index while the dynamic requests run.
  local _, launch, move, show, locations = open_source("cpp", "cpp", {
    "struct Shape { virtual int score(int x) const = 0; };",
    "struct Sq7Qux final : Shape { int score(int x) const override { return x*x; } };",
    "int add_one(int x) { return x + 1; }",
    "int call_add(int x) { return /* π🙂 */add_one(x); }",
    "int second(int x) { return add_one(x) + add_one(x + 1); }",
    "int main() { Sq7Qux sq; const Shape& base = sq; return base.score(call_add(second(2))); }",
  })
  local cmd = { clangd, "--background-index=false", "--enable-config=false", "--log=error", "-j=1" }
  launch("ship-clangd", cmd, nil, "utf-16")
  locations("definitions", 4, "add_one", { "3:4" })
  locations("type_definitions", 6, "sq", { "2:7" })
  locations("implementations", 1, "score", { "2:34" })
  locations("references", 4, "add_one", { "3:4", "5:27", "5:40" })
  locations("references", 4, "add_one", { "5:27", "5:40" }, { include_declaration = false })
  locations("references", 4, "add_one", { "3:4", "4:41", "5:27", "5:40" }, { include_current_line = true })
  locations("document_symbols", 3, "add_one", { "1:7", "1:27", "2:7", "2:34", "3:4", "4:4", "5:4", "6:4" })
  locations("document_symbols", 3, "add_one", { "3:4", "4:4", "5:4", "6:4" }, { symbols = { "Function" } })
  locations("document_symbols", 3, "add_one", { "1:27", "2:34" }, { ignore_symbols = { "Function", "Struct" } })
  locations("workspace_symbols", 3, "add_one", { "2:7" }, { query = "sq7qux" })
  local calls = show("incoming_calls", 3, "add_one", { entry_maker = function(it)
    return { value = it, ordinal = it.text, display = "from " .. it.text }
  end })
  local sites = {}
  for row in calls.picker.manager:iter() do
    sites[#sites+1] = row.display .. " " .. row.value.lnum .. ":" .. (row.value.col-1)
  end
  table.sort(sites)
  eq(sites, { "from call_add 4:41", "from second 5:27", "from second 5:40" }, "flattened calls and custom display")
  close()

  local dynamic = show("dynamic_workspace_symbols", 3, "add_one", { default_text = "add_one" })
  eq(#dynamic.items, 1, "initial workspace search")
  for i = 1, 32 do
    local q = i == 32 and "Sq7Qux" or i % 2 == 0 and "Shape" or "second"
    dynamic.picker:set_prompt(q)
  end
  wait("newest query", function()
    return dynamic.complete_gen == dynamic.generation and #dynamic.items == 1
      and dynamic.items[1].text:find("Sq7Qux", 1, true)
  end)
  assert(sent > 0, "no overlapping requests were cancelled")
  assert(dynamic.picker:get_selection().ordinal:match("Sq7Qux"), "stale result visible")
  dynamic.picker:set_prompt("add_one")
  dynamic.picker:close()
  assert(dynamic.closed and not dynamic._active, "dynamic request not cancelled when picker closed")
  close()

  -- Two independent servers negotiate different position encodings. The
  -- position after π and the astral emoji must still deduplicate by byte.
  local second = vim.deepcopy(cmd)
  second[#second + 1] = "--offset-encoding=utf-8"
  launch("ship-clangd-secondary", second, nil, "utf-8")
  locations("references", 4, "add_one", { "3:4", "4:41", "5:27", "5:40" }, { include_current_line = true })
  move(4, "add_one")
  local single = host.lsp_definitions({ initial_mode = "normal", jump_type = "edit", previewer = false })
  wait("deduplicated jump", function() return single.closed end)
  eq(api.nvim_win_get_cursor(0), { 3, 4 }, "direct definition jump")
  servers[#servers + 1] = "clangd"
end

local function test_pyright()
  local dir, launch, _, _, locations = open_source("py", "python", {
    "def add_one(x: int) -> int:",
    "    return x + 1",
    "def two(x: int) -> int:",
    "    return add_one(x) + add_one(x + 1)",
    "def invoke() -> int:",
    "    return two(3)",
  })
  vim.fn.writefile({ vim.json.encode({ include = { "probe.py" }, useLibraryCodeForTypes = false,
    typeCheckingMode = "off" }) }, dir .. "/pyrightconfig.json")
  launch("ship-pyright", { pyright, "--stdio" }, {
    python = { analysis = { autoSearchPaths = false, useLibraryCodeForTypes = false, diagnosticMode = "openFilesOnly" } },
  })
  locations("definitions", 4, "add_one", { "1:4" })
  locations("references", 4, "add_one", { "1:4", "4:11", "4:24" }, { include_current_line = true })
  locations("document_symbols", 1, "add_one", { "1:4", "3:4", "5:4" }, { symbols = "Function" })
  locations("incoming_calls", 1, "add_one", { "4:11", "4:24" })
  locations("outgoing_calls", 3, "two", { "4:11", "4:24" })
  servers[#servers + 1] = "Pyright"
end

local ok, err = xpcall(function()
  if clangd and clangd ~= "" then test_clangd() end
  if pyright and pyright ~= "" then test_pyright() end
  assert(#servers > 0, "Set CLANGD or PYRIGHT_LANGSERVER")
  eq(invalid, 0, "cancelled already completed LSP requests")
end, debug.traceback)
close()
for _, c in ipairs(clients) do c:stop() end
vim.wait(1000, function()
  for _, c in ipairs(clients) do if not c:is_stopped() then return false end end
  return true
end, 5)
for _, c in ipairs(clients) do if not c:is_stopped() then c:stop(true) end end
vim.fn.delete(root, "rf")
assert(ok, err)
print("PASS: native Ship production LSP " .. table.concat(servers, " + ") .. ", real positions, searches and call sites")
