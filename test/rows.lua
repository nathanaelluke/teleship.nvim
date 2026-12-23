-- Rows of the stock entry makers are built without calling the maker. A
-- wrapped maker does get called, so both must give the same rows.
local make = require("telescope.make_entry")
local finders = require("telescope.finders")
local sorters = require("telescope.sorters")
local builtin = require("telescope.builtin")
local open_active = dofile(vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/helper.lua")
local root = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/ship-rows"
vim.fn.mkdir(root, "p")

local function wrap(maker) return function(...) return maker(...) end end
local function dump(picker)
  local rows = {}
  for i, entry in ipairs(picker.finder.results) do
    -- Other fields are cached on the row once something, like drawing it, reads them.
    local row = { raw = { rawget(entry, 1), rawget(entry, "index") } }
    for _, key in ipairs({ "value", "ordinal", "filename", "path", "lnum", "col", "text", "kind", "index", "valid" }) do
      row[key] = entry[key]
    end
    row.shown = type(entry.display) == "function" and { entry:display() } or entry.display
    rows[i] = row
  end
  return rows
end
local function finish(picker, count, name)
  assert(vim.wait(5000, function() return picker.manager:num_results() == count end, 5),
    name .. ": " .. picker.manager:num_results())
  local rows = dump(picker)
  picker:close()
  return rows
end
local function same(name, a, b)
  assert(#a == #b, name)
  for i = 1, #a do assert(vim.deep_equal(a[i], b[i]), name .. " " .. i .. vim.inspect({ a[i], b[i] })) end
end

-- More than one batch and more than one read, with an unfinished last line.
local lines = {}
for i = 1, 5000 do lines[i] = "dir/file" .. i .. ".lua:" .. i .. ":3:text: " .. i end
lines[7], lines[8] = "", "caf\233"
local list = root .. "/list"
local file = assert(io.open(list, "wb"))
file:write(table.concat(lines, "\n"))
file:close()
local makers = {
  string = function() return make.gen_from_string({}) end,
  file = function() return make.gen_from_file({ cwd = root }) end,
  encoded = function() return make.gen_from_file({ file_entry_encoding = "latin1" }) end,
  grep = function() return make.gen_from_vimgrep({}) end,
  hooked = function()
    local maker = make.gen_from_file({})
    getmetatable(maker("probe")).__newindex = function(row, key, value) rawset(row, key, value * 10) end
    return maker
  end,
}
for name, new in pairs(makers) do
  local function run(maker)
    local picker = open_active(function()
      require("telescope.pickers").new({}, {
        finder = finders.new_oneshot_job({ "cat", list }, { entry_maker = maker }),
        sorter = sorters.empty(),
        previewer = false,
      }):find()
    end)
    return finish(picker, #lines, name)
  end
  local rows = run(new())
  assert(rows[5000].index == (name == "hooked" and 50000 or 5000), name)
  same(name, rows, run(wrap(new())))
end

local stock = make.gen_from_ctags
for _, size in ipairs({ 40, 4000 }) do
  local tags = { "!_TAG_OUTPUT_MODE\tu-ctags\t//" }
  for i = 1, size do
    tags[#tags + 1] = ("tag%d\tfile%d\t/^local tag%d = 1$/;\"\t%s\tline:%d"):format(i, i % 5, i, i % 2 == 0 and "f" or "v", i)
  end
  vim.fn.writefile(tags, root .. "/tags")
  for name, opts in pairs({
    plain = {}, sort = { only_sort_tags = true }, nokind = { show_kind = false }, line = { show_line = true },
    index = { entry_index = { kind = function(row) return "k" .. row.lnum, false end } },
  }) do
    opts = vim.tbl_extend("force", { ctags_file = root .. "/tags", cwd = root, previewer = false }, opts)
    local rows = finish(open_active(builtin.tags, opts), size, name)
    make.gen_from_ctags = function(o) return wrap(stock(o)) end
    same("tags " .. name, rows, finish(open_active(builtin.tags, opts), size, name))
    make.gen_from_ctags = stock
  end
end

-- Fields of single rows, as telescope.nvim makes them.
local function row(maker, opts, input, want)
  local entry = make["gen_from_" .. maker](opts)(input)
  if not want then return assert(entry == nil, maker) end
  for key, value in pairs(want) do
    assert(entry[key] == value, maker .. "." .. key .. ": " .. vim.inspect(entry[key]))
  end
  assert(entry.missing == nil and type(entry.display) == "function", maker)
end
row("git_commits", { current_file = "f" }, "abc a  message", { value = "abc", msg = "a  message", ordinal = "abc a  message", current_file = "f" })
row("git_commits", {}, "  abc x", { value = "abc", msg = "x", ordinal = "abc x" })
row("git_commits", {}, "abc", { value = "abc", msg = "<empty commit message>", ordinal = "abc <empty commit message>" })
row("git_commits", {}, "")
row("git_status", { cwd = "/r" }, "?? a/b c", { value = "a/b c", status = "??", ordinal = "?? a/b c", path = "/r/a/b c" })
row("git_status", { cwd = "/r" }, "a")
row("apropos", { sections = { "3" } }, "a, b (3)   -  about", { value = "a", ordinal = "a", keyword = "a, b (3)", section = "3", description = "about" })
row("apropos", { sections = { "1" } }, "a (3) - about")
local symbol = { filename = "f", lnum = 2, col = 3, text = "[Class]  Name", start = 1, finish = 4 }
row("lsp_symbols", {}, symbol, { value = symbol, ordinal = "f Name Class", symbol_name = "Name", symbol_type = "Class", lnum = 2, finish = 4 })
row("lsp_symbols", { path_display = "hidden" }, symbol, { ordinal = "Name Class" })
local problem = { filename = "f", lnum = 2, col = 3, text = "oops", type = "WARN" }
row("diagnostics", {}, problem, { value = problem, ordinal = "f oops", type = "WARN", text = "oops" })
row("diagnostics", { path_display = "hidden" }, problem, { ordinal = " oops" })
-- Unlike telescope.nvim's, paths are simplified.
row("git_status", { cwd = "/r" }, " M a/./b/", { path = "/r/a/b" })
-- entry_index sees every field before the row does.
row("buffer_lines", { entry_index = {
  text = function(entry) return entry.lnum .. "!" end,
  lnum = function() return 9, true end,
} }, { filename = "f", lnum = 1, text = "x" }, { text = "9!", lnum = 9, ordinal = "x", filename = "f" })

vim.fn.delete(root, "rf")
print("PASS: stock rows match those of a wrapped entry maker and of telescope.nvim")
