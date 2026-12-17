-- Test harness only; no Lua source is installed in the native module.
local pinned = assert(vim.env.UPSTREAM_DIR) .. "/lua/telescope/"
local function reference(name) return assert(loadfile(pinned .. name .. ".lua"))() end
-- Compare the standalone finder to pinned Telescope with Plenary on Linux.
local function check_picker()
  local temp=vim.fn.tempname()
  assert(vim.fn.mkdir(temp.."/source","p")==1)
  for _,path in ipairs({"source/test.h","mixed test.sh","elsewhere.txt"}) do
    assert(vim.fn.writefile({"test"},temp.."/"..path)==0)
  end
  vim.o.columns, vim.o.lines=142,38
  require("telescope").setup({})
  local picker,done
  require("telescope.builtin").find_files({
    cwd=temp,find_command={"rg","--files","--sort","path"},previewer=false,
    default_text="te",initial_mode="normal",
    attach_mappings=function(buf)
      picker=require("telescope.actions.state").get_current_picker(buf)
      return true
    end,
    on_complete={function() done=true end}
  })
  assert(vim.wait(5000,function() return picker and done and picker:get_selection() end,5),
    "standalone fzy finder never completed")
  local selected=picker:get_selection()
  local score=require("telescope.algos.fzy").score("te","source/test.h")
  require("telescope.actions").close(picker.prompt_bufnr)
  vim.fn.delete(temp,"rf")
  assert(math.abs(score-1.845)<1e-12, "Linux fzy slash bonus missing: "..score)
  assert(selected.ordinal=="source/test.h", "wrong standalone fzy selection: "..selected.ordinal)
end
if vim.env.NATIVE_COMBINED then
  assert(not pcall(require, "plenary.path"), "standalone finder check requires a clean runtime")
  check_picker()
end
local function get(sep)
  package.loaded["plenary.path"] = nil
  package.preload["plenary.path"] = sep >= 0 and function()
    return {path={sep=string.char(sep)}}
  end or nil
  package.loaded["telescope.algos.fzy"] = nil
  local native = require("telescope.algos.fzy")
  -- A supported upstream install always has Plenary. Its standalone
  -- require fallback spells the key "separator", while fzy uses "sep".
  -- Compare standalone Ship with the working upstream Linux install.
  if sep < 0 then package.loaded["plenary.path"] = {path={sep="/"}} end
  local expected = reference("algos/fzy")
  for k in pairs(expected) do assert(debug.getinfo(native[k]).what == "C", k .. " is not native") end
  for _, key in ipairs({"get_score_min","get_score_max","get_score_floor"}) do
    assert(native[key]() == expected[key](), key)
  end
  return {native, expected}
end
local mods = {get(-1),get(47),get(92)}
local sorters = setfenv(assert(loadfile(pinned .. "sorters.lua")), setmetatable({
  require=function(k)
    assert(k=="telescope.log" or k=="telescope.utils")
    return {}
  end,
},{__index=_G}))()
for _, pair in ipairs(mods) do pair[3]=sorters.get_fzy_sorter({fzy_mod=pair[2]}) end
local tested = 0
local function check(pair, a,b)
  local native, expected, sorter = unpack(pair)
  assert(native.has_match(a,b) == expected.has_match(a,b))
  local score,positions=native.both(a,b)
  assert(score==expected.score(a,b) and score==native.score(a,b))
  assert(vim.deep_equal(positions, expected.positions(a,b)) and vim.deep_equal(positions,native.positions(a,b)))
  assert(native.rank(a,b)==sorter:scoring_function(a,b))
  tested=tested+1
end
for _, pair in ipairs(mods) do
  for _, input in ipairs({
    {"",""},{"a",""},{"","b"},{"abc","bca"},{"a","a"},{"a","A"},{"abc","a/b.c"},
    {"A","//A"},{"a","\\a"},{"a","-A"},{"ab","foo/Ä_Ba.Bc"},{"\0","/\0"},
    {"\255\128","x\255\n\128"},{"A_","A.Bc_"},{"a",("a"):rep(1025)},
    {("a"):rep(1025),("a"):rep(1025)}, {("a"):rep(1025),("a"):rep(1024)},
  }) do check(pair,unpack(input)) end
end
math.randomseed(39003)
local stress = vim.env.SHIP_GC == "stress"
for i=1,stress and 50 or 4000 do
  local n, alphabet=math.random(0,60),"aabbCCD.e-_ /\\AB"
  local a,b={},{}
  for j=1,n do
    local k=math.random(#alphabet)
    b[j]=i%5==0 and string.char(math.random(0,255)) or alphabet:sub(k,k)
    if i%3~=0 and math.random(4)==1 then a[#a+1]=(i%2==0) and b[j]:lower() or b[j]:upper() end
  end
  if i%3==0 then for j=1,math.random(0,17) do a[j]=string.char(math.random(0,255)) end end
  check(mods[math.random(3)],table.concat(a),table.concat(b))
  if i%113==0 then collectgarbage() end
end
if not stress then
  for n=0,255 do local byte=string.char(n); check(mods[2],byte,'/'..byte..'.'..byte..byte) end
  check(mods[2], ("a"):rep(1023), ("A"):rep(512).."/"..("a"):rep(511))
  local large=("a"):rep(1048576) .. "\0B"
  check(mods[3],"a\0b",large)
  -- Keep a callback alive through a module cache eviction and full GC.
  local fn=mods[2][1].positions
  mods=nil
  package.loaded["telescope.algos.fzy"]=nil
  collectgarbage(); collectgarbage()
  assert(vim.deep_equal(fn("fx","fileExtension"),{1,6}))
end
print(("PASS: %d native fzy cases, five operations per pair, three separator modes%s"):format(tested,stress and " with SHIP_GC=stress" or ""))
