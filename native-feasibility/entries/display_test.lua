-- Execute in two separate processes. The native process has no reference
-- Telescope, Plenary or Lua plugin on runtimepath, even for helper lookups.
local out=assert(vim.env.ENTRY_TEST_OUT)
local native=vim.env.ENTRY_RUNTIME
if native then
  vim.opt.rtp:prepend(native)
else
  vim.opt.rtp:prepend((vim.env.PLENARY_DIR or vim.fn.getcwd() .. '/plenary'))
  vim.opt.rtp:prepend((vim.env.UPSTREAM_DIR or vim.fn.getcwd() .. '/upstream'))
end

local display=require "telescope.pickers.entry_display"
local state
if native then
  assert(debug.getinfo(display.create).what=='C')
  state={}
  package.loaded['telescope.state']=state
else state=require 'telescope.state' end
state.get_status = function()
  return { layout = { results = { winid = vim.api.nvim_get_current_win() } }, picker = { selection_caret = '▶ ' } }
end
local oracle=out..'/display.mpack'
local checks={}
if native then
  local f=assert(io.open(oracle,'rb'))
  checks=vim.mpack.decode(f:read('*a'))
  f:close()
end
local count=0
local function record(value,why)
  count=count+1
  local text=vim.inspect(value,{newline='',indent=''})
  if native then
    assert(checks[count]==text, ('#%d %s: \ngot %s\nref %s'):format(count,why,text,tostring(checks[count])))
  else checks[count]=text end
end
local original = vim.o.ambiwidth
for _, ambi in ipairs({ "single", "double" }) do
  vim.o.ambiwidth = ambi
  for _, str in ipairs({ "abcde", "アイウエオ", "├─┤", "á💡é", 123456789, "foo\tbar" }) do
    for _, dir in ipairs({ 1, -1, 0 }) do
      for width = 0, 12 do
        for _, dots in ipairs({ "…", "..." }) do
          record(display.truncate(str, width, dots, dir),
            ("%s %s limit=%d dir=%d dots=%s"):format(ambi, str, width, dir, dots))
        end
      end
    end
  end
  for _, sep in ipairs({ " ", " │ ", "▏", "" }) do
    for _, justify in ipairs({ true, false }) do
      local config = {
        separator = sep, separator_hl = "Border",
        hl_chars = { ["["] = "Open", ["]"] = "Close" },
        items = { { width = 5, right_justify = justify }, { width = 0.25 }, { remaining = true } },
      }
      local a = display.create(config)
      local function style() return { { { 0, 2 }, "Prefix" }, { { 5, 8 }, "Suffix" } } end
      for _, row in ipairs({
        { { 321, "Number" }, { "[name] with trailing blanks   ", "Name" }, { "tail", style } },
        { { "アイウ", "Number" }, { "[two] hi", style }, { "tail   ", "Name" } },
        { "one", "", " x [] " },
        { "   ", "text" },
      }) do
        record({ a(row) }, "columns")
      end
    end
  end
end
local picker = { count = 0, _increment = function(self, k)
  assert(k == "display_fn")
  self.count = self.count + 1
end }
for _, e in ipairs({
  { display = "constant" },
  { display = function(_, p) assert(p == picker); return "callback", { { { 0, 1 }, "Group" } } end },
  { display = 42 },
}) do
  record({ display.resolve(picker, e) }, "resolve")
end

assert(picker.count==1)
vim.o.ambiwidth=original
for _,width in ipairs({0,1,4,200,0.3,{0.9,max=23},{0.1,min=17},{padding=5},{padding=0.15},
    function(_,x,y) return math.min(x-5,y+2) end}) do
  local a=display.create{separator=' | ',items={{width=width},{remaining=true}}}
  for _,row in ipairs({{'🛠 mixed-width string with whatever more text here','tail'},
             {{'one','Group'},'last'},{'two'}}) do
    record({a(row)},'custom width')
  end
end
local calls=0
local a=display.create{separator='|',items={{width=function(_,cols,rows)
  calls=calls+1
  assert(cols==vim.api.nvim_win_get_width(0)-#'▶ ')
  assert(rows==vim.api.nvim_win_get_height(0))
  return 8
end}}}
a{'abc'};a{'123'}
assert(calls==1)
-- Generator columns and alignment are captured at creation. Width remains
-- lazy; the separator and separator highlights are read per display call.
do
  local spec={width=6,right_justify=true}
  local remaining={remaining=true}
  local config={separator='|',items={spec,remaining}}
  local render=display.create(config)
  spec.width=9
  spec.right_justify=false
  remaining.width=12
  config.items={{width=1}}
  config.separator=' » '
  local group={name='a user-supplied highlight object'}
  local label,spans=render({{'v',group},'tail'})
  assert(rawequal(group,spans[1][2]))
  record({label,spans},'snapshot columns + group identity')
  spec.width=1
  record({render({'more','tail'})},'width cached after first use')
end
for _,word in ipairs({'éclat','noël🐾','🌲🌳️','abc漢字é','naïve-café','𐐷text','️Z','	Xy','漢	語'}) do
  for width=0,10 do
    for _,direction in ipairs({1,0,-1}) do
      record(display.truncate(word,width,'…',direction),'graphemes: '..word..' width '..width..' dir '..direction)
    end
  end
end
local err={}
for _,case in ipairs({
  function() display.resolve(picker,{display=function() error(err) end}) end,
  function() a{{'test',function() error(err) end}} end,
  function() display.resolve(picker,setmetatable({},{__index=function()error(err) end})) end,
  function() display.create{items={{width=function() error(err) end}}}{'test'} end,
}) do
  for _=1,250 do
    local ok,failure=pcall(case)
    assert(not ok and rawequal(err,failure))
  end
end
collectgarbage(); collectgarbage()
assert(a{'abc'}=='abc     ')
if native then assert(count==#checks)
else local f=assert(io.open(oracle,'wb')); f:write(vim.mpack.encode(checks));f:close() end
print((native and 'native' or 'upstream')..' display: '..count..' checks')
