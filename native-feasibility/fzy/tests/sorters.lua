local port = require("telescope.sorters")
local native_fzy = require("telescope.algos.fzy")
local distance = require("telescope.algos.string_distance")
assert(debug.getinfo(port.new).what=="C" and debug.getinfo(native_fzy.positions).what=="C" and debug.getinfo(distance).what=="C")
-- Load the pinned implementation and its scoring dependencies by filename.
-- Do not add upstream to runtimepath: Neovim checks .lua before native .so.
local source = assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/"
local dependencies = {}
local oracle = setmetatable({
  require = function(name) return dependencies[name] or require(name) end,
}, { __index = _G })
local function upstream(path)
  return setfenv(assert(loadfile(source .. path .. ".lua")), oracle)()
end
for _, path in ipairs { "log", "state", "algos/fzy", "algos/string_distance", "utils" } do
  dependencies["telescope." .. path:gsub("/", ".")] = upstream(path)
end
local reference = upstream("sorters")

local function eq(actual, expected, label)
  if not vim.deep_equal(actual, expected) then
    error(("%s: expected %s; got %s"):format(label, vim.inspect(expected), vim.inspect(actual)), 2)
  end
end
-- Checking the public factories alone would not catch a misconfigured picker.
if vim.env.NATIVE_COMBINED then
  local config = require("telescope.config").values
  for _, key in ipairs { "file_sorter", "generic_sorter" } do
    assert(config[key] == port.get_fzy_sorter, key .. " must reference the stock fzy factory")
    local expected, actual = reference.get_fzy_sorter {}, config[key] {}
    eq(actual.discard, expected.discard, key .. " discard")
    for _, inputs in ipairs {
      { "README.md", "src/mix:12:3:note.lua" }, { "README.md", "README.md" },
      { "ff", "foo/file.lua" }, { "missing", "file.lua" }, { "", "README.md" },
    } do
      local prompt, line = unpack(inputs)
      eq(actual:scoring_function(prompt, line), expected:scoring_function(prompt, line), key .. " score")
      eq(actual:highlighter(prompt, line), expected:highlighter(prompt, line), key .. " highlights")
    end
  end
end
for key in pairs(reference) do assert(port[key], "missing sorter API: " .. key) end
for key in pairs(reference.Sorter) do assert(port.Sorter[key], "missing Sorter method: " .. key) end

local cases = {
  { "", "" }, { "", "alpha" }, { "abc", "" }, { "ABC", "abc" }, { "abc", "ABC" },
  { "abc def", "abc d" }, { "ABC def", "ABC def ghi" }, { "abc def", "abc def ghi" },
  { " abc   def\t", "def abc" }, { "x y", "x" }, { " x", "" }, { "x", "" },
  { "foo.B", "path/foo.Bar" }, { "abc", "abcabc" }, { "file", "folder/File.h" },
  { "à", "Çàé" }, { "\0", "x\0y" }, { "\255\0", "x\255\0" }, { "🎵", "👩🎵" },
  { "a a ", "aa" }, { "\tB\v\fA\r\n c", "ABC" }, { "%+.-", ".%+.-" },
}
math.randomseed(34518)
local symbols = "abbA_x09-/\t\r\n\v\f .\0\255"
local function sample(n)
  local out = {}
  for i = 1, math.random(n) do
    local j = math.random(#symbols)
    out[i] = symbols:sub(j, j)
  end
  return table.concat(out)
end
for i = 1, 140 do
  local a, b = sample(8), sample(21)
  if i % 3 == 0 then b = b .. a:upper() .. sample(5) end
  cases[#cases + 1] = { a, b }
end

local count = 0
local function compare(name, smartcase)
  local oracle, actual = reference[name](), port[name]()
  for i, pair in ipairs(cases) do
    local prompt, line = pair[1], pair[2]
    local entry = { index = (i - 1) % 24, ordinal = line }
    local label = ("%s[%d] smartcase %s"):format(name, i, tostring(smartcase))
    eq(actual:scoring_function(prompt, line, entry), oracle:scoring_function(prompt, line, entry), label)
    if oracle.highlighter then
      eq(actual:highlighter(prompt, line), oracle:highlighter(prompt, line), label .. " highlights")
    end
    count = count + 1
  end
end
local original = vim.o.smartcase
for _, setting in ipairs({ false, true }) do
  vim.o.smartcase = setting
  compare("get_substr_matcher", setting)
end
vim.o.smartcase = original
for _, name in ipairs({
  "get_generic_fuzzy_sorter", "get_fuzzy_file", "get_fzy_sorter", "fuzzy_with_index_bias",
  "highlighter_only", "get_levenshtein_sorter", "empty",
}) do compare(name, original) end

local function lifecycle(lib)
  local events = {}
  local function note(...) events[#events + 1] = { ... } end
  local function added(score, entry) note("add", score, entry.index); return "added" end
  local function removed(entry) note("remove", entry.index); return "removed" end
  local sorter = lib.new({
    init = function(s) note("init", s._status) end,
    start = function(s, prompt) note("start", s._status, prompt) end,
    finish = function(s, prompt) note("finish", s._status, prompt) end,
    destroy = function(s) note("destroy", s._status) end,
    discard = true,
    scoring_function = function(s, prompt, ordinal, entry, add, filter)
      note("score", s._status, prompt, ordinal, entry.index, add == added, filter == removed)
      return prompt == "a" and -1 or 3
    end,
  })
  local entry = { ordinal = "entry", index = 7 }
  assert(not sorter:score("", nil))
  assert(not sorter:score("", {}))
  sorter:_init()
  assert(not sorter:score("a", entry, added, removed))
  for _, prompt in ipairs({ "a", "a", "ab", "b", "a", "", "aa" }) do
    sorter:_start(prompt)
    note(sorter:score(prompt, entry, added, removed))
    sorter:_finish(prompt)
    assert(not sorter:score(prompt, entry, added, removed))
  end
  sorter:_destroy()
  assert(not sorter:score("", entry))
  note(lib.Sorter:new({ score = function() return 42 end }):score("abc", entry))
  return events
end
eq(lifecycle(port), lifecycle(reference), "lifecycle, custom callbacks and discard resets")

local function prefilter(lib)
  local events = {}
  for _, delimiter in ipairs({ ":", "#", "@" }) do
    local opts = {
      sorter = lib.get_fzy_sorter(), tag = "kind",
      delimiter = delimiter ~= ":" and delimiter or nil,
    }
    local sorter = lib.prefilter(opts)
    local function added(score) return score end
    local function removed() return -1 end
    for _, query in ipairs({ "", ":", ":tag", ":tag a", ":tag:abc", ":taG:a", ":nope:abc", ":tag:one two", "xyz" }) do
      local prompt = query:gsub(":", delimiter)
      sorter:_start(prompt)
      for _, tag in ipairs({ "Tag", "unTAGged", "mismatch", "tag" }) do
        local result = sorter:score(prompt, { kind = tag, ordinal = "abc", index = 1 }, added, removed)
        events[#events + 1] = { result, sorter.tags[tag], sorter:_was_discarded(prompt, "abc") }
      end
    end
    assert(sorter == opts.sorter and opts.delimiter == delimiter and sorter._delimiter == delimiter)
  end
  local custom = lib.prefilter({
    sorter = lib.empty(),
    filter_function = function(self, query, line, other)
      events[#events + 1] = { self == other, query, line }
      return -1
    end,
  })
  events[#events + 1] = { custom:filter_function(":kind query", { ordinal = "test" }) }
  return events
end
eq(prefilter(port), prefilter(reference), "prefilter tags, custom delimiters and queries")

local function hooks(lib)
  local calls = {}
  local mod = {
    has_match = function(q) return q ~= "missing" end,
    score = function(q) return q == "" and -20 or 4 end,
    positions = function(q, line) return { #q, #line } end,
    get_score_floor = function() return -12 end,
    get_score_min = function() return -20 end,
  }
  local custom = lib.get_fzy_sorter({ fzy_mod = mod })
  for _, prompt in ipairs({ "missing", "", "hit" }) do
    calls[#calls + 1] = { custom:scoring_function(prompt, "foo"), custom:highlighter(prompt, "foo") }
  end
  for _, name in ipairs({ "get_generic_fuzzy_sorter", "get_fuzzy_file", "fuzzy_with_index_bias" }) do
    local opts = { ngram_len = 5, highlighter = function(_, q) return { q } end }
    local sorter = lib[name](opts)
    calls[#calls + 1] = { opts.ngram_len, sorter:highlighter("hello", "hi") }
  end
  return calls
end
eq(hooks(port), hooks(reference), "custom fzy module and highlighter hooks")
-- The pinned telescope_spec.lua:98 case is marked pending. It changes the
-- second query to "abcdef" (no matching bigram), then omits the filter
-- callback. Reproduce the actual case and the intended same-query comparison
-- independently, without changing the pinned tests or the rank formula.
local function multiple_finds(lib)
  local file = lib.get_fuzzy_file()
  local multiple = { ordinal = "exercises/generics/generics2.rs" }
  local single = { ordinal = "exercises/generics/README.md" }
  local first = file:score("generics", multiple)
  local ok, err = pcall(file.score, file, "abcdef", single)
  assert(not ok and (tostring(err):find("cb_filter", 1, true) or tostring(err):find("attempt to call a nil value",1,true)), tostring(err))
  assert(file:scoring_function("abcdef", single.ordinal) == -1)
  assert(file:score("abcdef", single, nil, function(entry)
    assert(entry == single)
    return "filtered"
  end) == "filtered")
  local second = file:score("generics", single)
  assert(first < second, "the repeated filename match must rank first")
  -- The generic namesake supplies bare strings, not entries with .ordinal.
  local generic = lib.get_generic_fuzzy_sorter()
  assert(generic:score("generics", multiple.ordinal) == nil)
  assert(generic:score("abcdef", single.ordinal) == nil)
  return { first, second }
end
eq(multiple_finds(port), multiple_finds(reference), "upstream pending file-sort comparison and same-query control")


local function edge_filters(lib)
  local out={}
  local opts={tag=1,sorter=lib.empty(),filter_function=function(self,q,tag,again)
    out[#out+1]={q,tag,self==again}
    return q=="reject" and -1 or 0
  end}
  local sorter=lib.prefilter(opts)
  for _,v in ipairs({
    {":insert:ok","insert"},{":abc:tail","abc"},{":abc stuff","abc"},
    {":a\255\0b ok","a\255\0b"},{":\194\160x\194\160 abc","x"},
    {":reject:r","rejected"}
  }) do
    local entry=setmetatable({ordinal="match"},{__index=function(_,key)
      if key==1 then return v[2] end
    end})
    sorter:_start(v[1])
    local result=sorter:score(v[1],entry,function(s) return s end,function() return -1 end)
    out[#out+1]={result,type(sorter.tags.insert),sorter.tags.abc}
  end
  opts.delimiter="#"
  out[#out+1]={sorter:filter_function("#tag#content",{"hello"})}
  local f=lib.new({filter_function=function() return 0,false end, scoring_function=function(_,q) return q end})
  out[#out+1]={f:score("prompt",{ordinal="x"})}
  local bias=lib.fuzzy_with_index_bias()
  for _,index in ipairs({0,0.125,1.5,7.5,-1,1e12,math.huge,"3.25"}) do
    out[#out+1]=bias:scoring_function("a","abc",{index=index})
  end
  local hi=lib.highlighter_only({fzy_mod={positions=function() return {1},nil,"tag" end}})
  out[#out+1]={hi:highlighter("x","xyz")}
  return out
end
eq(edge_filters(port),edge_filters(reference),"tag named insert, numeric fields, byte predicates, option identity, false prompt, multireturn")

do
  local ref=dependencies["telescope.algos.string_distance"]
  local metric=port.get_levenshtein_sorter()
  local prefix=("p\0"):rep(vim.env.SHIP_GC and 1024 or 262144)
  local suffix=("\255s"):rep(vim.env.SHIP_GC and 1024 or 262144)
  local whole=prefix..suffix
  assert(distance(whole,whole)==0 and metric:scoring_function(whole,whole)==0)
  for _,pair in ipairs({{"","extra"},{"same","sam3"},{"aa","aaa"},{"ab","ba"},{"\0x\255","\255\0x"}}) do
    local a,b=prefix..pair[1]..suffix,prefix..pair[2]..suffix
    local expected=ref(pair[1],pair[2])
    assert(distance(a,b)==expected and metric:scoring_function(b,a)==expected)
  end
  math.randomseed(194)
  for i=1,100 do
    local function letters()
      local t={}
      for _=1,math.random(0,15) do t[#t+1]=string.char(math.random(0,4)) end
      return table.concat(t)
    end
    local a,b=letters(),letters()
    assert(distance(a,b)==ref(a,b))
  end
  package.loaded["telescope.algos.string_distance"]=function(a,b) return a,nil,b end
  local x,y,z=metric:scoring_function("left","right")
  package.loaded["telescope.algos.string_distance"]=distance
  assert(x=="left" and y==nil and z=="right")
end
local sentinel = {}
local fault = function() error(sentinel) end
local bad_entry = setmetatable({}, {__index=fault})
local bad = port.new({ scoring_function=fault })
local ok_sort = port.new({ scoring_function=function() return 0.75 end })
local bad_writer = setmetatable(port.empty(), {__index=port.Sorter, __newindex=fault})
local bad_opts = setmetatable({}, {__newindex=fault})
local bad_prefilter = setmetatable({sorter=port.empty()}, {__newindex=fault})
local entry = { ordinal="abc" }
port.Sorter.__newindex=fault
assert(port.get_fzy_sorter().discard)
assert(port.get_generic_fuzzy_sorter().scoring_function)
port.Sorter.__newindex=nil
for i=1,1000 do
  for _, pair in ipairs({{bad, entry}, {ok_sort, bad_entry}}) do
    local ok, err = pcall(pair[1].score, pair[1], "a", pair[2])
    assert(not ok and err==sentinel, tostring(err))
  end
  for _, invocation in ipairs({
    {bad_writer._init,bad_writer},
    {port.fuzzy_with_index_bias,bad_opts},
    {port.prefilter,bad_prefilter}
  }) do
    local ok,err=pcall(unpack(invocation))
    assert(not ok and err==sentinel, tostring(err))
  end
  local a,b,c = ok_sort:score("a", entry, function(sc,ent) return sc, nil, ent end)
  assert(a==0.75 and b==nil and c==entry)
end
print(("PASS: %d native sorter comparisons, lifecycle, discard, prefilter and custom callbacks, 5000 exceptions"):format(count))
