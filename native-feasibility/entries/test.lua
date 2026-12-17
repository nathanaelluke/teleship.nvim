-- External consumer: no code here is loaded by the compiled plugin.
local native = vim.env.ENTRY_RUNTIME
if native then
  vim.opt.rtp:prepend(native)
else
  vim.opt.rtp:prepend((vim.env.PLENARY_DIR or vim.fn.getcwd() .. '/plenary'))
  vim.opt.rtp:prepend((vim.env.UPSTREAM_DIR or vim.fn.getcwd() .. '/upstream'))
end
local m = require('telescope.make_entry')
local n = 0
local function eq(a,b,label)
  n = n + 1
  assert(vim.deep_equal(a,b),(label or tostring(n))..': '..vim.inspect(a)..' ~= '..vim.inspect(b))
end
local function same(a,b,label)
  n = n + 1
  assert(rawequal(a,b),label or tostring(n))
end
same(m,require('telescope.make_entry'))
if native then assert(debug.getinfo(m.gen_from_string).what == 'C') end
local values = {'', 'abc', ' \t ', 'café 🇺🇸', 'á\0b\0c', '\255bad\254', 0, false, true, {}, newproxy(true), function()end, coroutine.create(function()end)}
local a,b=m.gen_from_string(),m.gen_from_string()
for _,v in ipairs(values) do
  local r=a(v)
  same(getmetatable(r),getmetatable(a(v)))
  assert(not rawequal(getmetatable(r),getmetatable(b(v))))
  same(rawget(r,1),v)
  for _,k in ipairs({'value','ordinal','display'}) do
    same(rawget(r,k),nil)
    same(r[k],v)
    same(rawget(r,k),nil)
  end
  same(r[{}],nil)
  same(r.no_such_field,nil)
  r[1]='replacement'
  eq(r.ordinal,'replacement')
end
local o={entry_index={}}
local calls=0
local observed
o.entry_index.ordinal = function(row,opts)
  same(opts,o)
  same(row,observed)
  calls=calls+1
  return {row.value,opts},true
end
local make=m.gen_from_string(o)
observed=make('record')
local ordinal=observed.ordinal
same(rawget(observed,'ordinal'),ordinal)
same(observed.ordinal,ordinal)
same(ordinal[2],o)
eq(ordinal[1],'record')
eq(calls,1)
o.entry_index.display=function(row,opts)
  same(opts,o)
  return false,true
end
eq(observed.display,'record')
eq(observed.display,false)
local key={}
local answer=newproxy(true)
o.entry_index[key]=function() return answer, false end
same(observed[key],answer)
same(rawget(observed,key),nil)
local err={}
o.entry_index.bad=function() error(err) end
for j=1,64 do
  local success,detail=pcall(function()return observed.bad end)
  eq(success,false)
  same(detail,err)
end
local fields=setmetatable({truthy=answer, no=false},{__index=function(_,k) if k=='late' then return key end end})
local t=m.set_default_entry_mt(fields,o)
same(rawget(t,'truthy'),nil)
same(t.truthy,answer)
same(rawget(t,'truthy'),answer)
same(t.no,false)
same(rawget(t,'no'),nil)
same(t.late,key)
same(rawget(t,'late'),key)
local highs=m.gen_from_highlights()
for _,v in ipairs({'Normal','😊','\0ß','\255other'}) do
  local h=highs(v)
  same(h.display,highs(v).display)
  eq({h.display(h)},{v,{{{0,#v},v}}})
  eq(h.ordinal,v)
end
local marks=m.gen_from_marks()
local mark=marks({line='a line',filename='demo',lnum=32,col=6})
eq({mark.value,mark.display,mark.ordinal,mark.lnum,mark.start,mark.col,mark.filename},{'a line','a line','a line',32,32,6,'demo'})
-- Reentrancy, identity and reclamation. A surviving row retains its opts,
-- but not unrelated rows or the creator closure.
local weak=setmetatable({},{__mode='v'})
local function make_retained()
  local opts={entry_index={}}
  local creator=m.gen_from_string(opts)
  local token=newproxy(true)
  opts.entry_index.value=function(r,actual) same(opts,actual); return b(r[1]).ordinal end
  local row=creator(token)
  weak[1],weak[2],weak[3],weak[4],weak[5]=opts,creator,token,row,creator('garbage')
  return row
end
local keep=make_retained()
collectgarbage();collectgarbage()
same(keep.value,weak[3])
same(weak[2],nil)
same(weak[5],nil)
assert(weak[1] and weak[3] and weak[4])
keep=nil
collectgarbage();collectgarbage()
same(next(weak),nil)
for i=1,5000 do
  local row=m.gen_from_string({entry_index={ordinal=function(r) return r.value, true end}})(i)
  eq(row.ordinal,i)
end
print((native and 'native' or 'upstream')..' make_entry: '..n..' assertions')
