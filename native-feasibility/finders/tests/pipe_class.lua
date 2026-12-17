-- Run the same contract against a clean native runtime and the pinned reference.
-- Set SHIP_FINDER_NATIVE for native, or set both UPSTREAM_DIR and PLENARY_DIR.
local native=vim.env.SHIP_FINDER_NATIVE
if native then
  vim.opt.runtimepath:prepend(native)
else
  vim.opt.runtimepath:prepend(assert(vim.env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(vim.env.UPSTREAM_DIR))
end
local job=require'telescope.async_job'
local function eq(a,b)
  assert(vim.deep_equal(a,b), vim.inspect({a,b}))
end
if native then assert(not package.loaded['plenary.class']) end
local base,object=job.LinesPipe.super,job.LinesPipe.super.super
local size=0
for _,kind in ipairs({'NullPipe','ChunkPipe','LinesPipe','ErrorPipe'}) do
  local cls=job[kind]
  assert(rawequal(getmetatable(cls),base))
  assert(rawequal(getmetatable(cls.super),object))
  assert(rawequal(cls.super.super,object))
  assert(cls.__index==cls and cls.__call==object.__call)
  assert(tostring(cls)=='Object' and tostring(cls.super)=='Object')
  for _,key in ipairs({'new','__call','__tostring','__index','super'}) do
    assert(rawget(cls,key)~=nil,key)
  end
  local obj=cls()
  assert(obj:is(cls) and obj:is(base) and obj:is(object))
  assert(not obj:is(obj) and not obj:is(false))
  assert(tostring(obj)=='Object')
  assert(type(obj.eof_tx)=='function' and type(obj.eof_rx)=='function')
  if kind=='NullPipe' then
    local count
    obj.eof_rx(function(...)count=select('#',...)end)
    assert(count==1)
    assert(not pcall(obj.eof_tx))
  else
    obj.eof_tx('first',nil,'third',false)
    local count,values
    obj.eof_rx(function(...)count=select('#',...);values={...}end)
    assert(count==4);eq(values,{'first',nil,'third',false})
    assert(not pcall(obj.eof_tx))
    assert(not pcall(obj.eof_rx,function()end))
  end
  obj:close()
  size=size+1
end
local sub=job.LinesPipe:extend()
function sub:__tostring()return 'custom:'..self.value end
function sub:new(v)
  sub.super.new(self)
  self.value=v
end
local function mark(self) return self.value end
sub:implement({mark=mark,ignore='not a function',read=function()error('override')end},
              {mark=function()error('second')end,twice=function(self)return self.value*2 end})
local child=sub:extend()
local item=child(37)
assert(rawequal(item.read,job.LinesPipe.read))
assert(item:is(child) and item:is(sub) and item:is(job.LinesPipe) and item:is(object))
assert(not item:is(job.NullPipe))
assert(rawequal(item.mark,mark) and item:mark()==37 and item:twice()==74 and item.ignore==nil)
assert(tostring(item)=='custom:37' and rawequal(rawget(child,'__tostring'),sub.__tostring))
local got
item.eof_rx(function(...)got={...}end)
item.eof_tx('pending',42)
eq(got,{'pending',42})
item:close()

-- The same EOF receiver is an async leaf as well as a callback interface.
local pending=job.ChunkPipe()
local value
local task=coroutine.create(function()value=pending.eof_rx()end)
local ok,leaf,nargs=coroutine.resume(task)
assert(ok and type(leaf)=='function' and nargs==1 and coroutine.status(task)=='suspended')
leaf(function(...)assert(coroutine.resume(task,...))end)
pending.eof_tx('resumed')
assert(value=='resumed' and coroutine.status(task)=='dead')
pending:close()
local sentinel={}
local hostile=job.NullPipe:extend()
function hostile:__newindex()error(sentinel)end
for _=1,100 do
  local worked,err=pcall(hostile)
  assert(not worked and rawequal(err,sentinel))
end
if native then
  -- A failing subscriber cannot leak the pipe or strand a reader.
  local failing=job.LinesPipe()
  failing.eof=true
  failing.eof_rx(function() error(sentinel) end)
  local sent,raised=pcall(failing.close,failing,false)
  assert(not sent and rawequal(raised,sentinel) and failing.handle:is_closing())
  failing:close()
  -- Native close drains a real process pipe before announcing EOF.
  local pipe,seen=job.LinesPipe(),0
  pipe.eof_rx(function()seen=seen+1 end)
  local j=job.spawn({'printf','test\n',stdout=pipe})
  local lines={}
  for v in pipe:iter(false) do lines[#lines+1]=v end
  assert(vim.wait(2000,function()return j.is_shutdown and seen==1 end))
  eq(lines,{'test'})
  assert(pipe.handle:is_closing())
end
print(('PASS %s: %d pipe classes, inheritance, mixins, protected errors, EOF channels'):format(native and 'native' or 'reference',size))
