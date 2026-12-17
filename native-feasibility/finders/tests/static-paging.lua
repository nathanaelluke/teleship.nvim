-- Callback/coroutine fairness, cancellation and original entry identity.
vim.opt.rtp:prepend(assert(vim.env.SHIP_FINDER_NATIVE))
local finders=require("telescope.finders")
local raw={}
for i=1,20017 do raw[i]={value=i,ordinal=tostring(i),display="item "..i} end
local f=finders.new_table({results=raw,entry_maker=function(x)return x end})
local function wait(ok,label) assert(vim.wait(vim.env.SHIP_GC=="stress" and 120000 or 10000,ok,1),label) end
local function drive(task)
  local co=coroutine.create(task)
  local finished, count=false,0
  local function resume(...)
    local success, leaf, args=coroutine.resume(co,...)
    assert(success,leaf)
    if coroutine.status(co)=="dead" then finished=true;return end
    count=count+1
    assert(type(leaf)=="function" and args==1)
    leaf(resume)
  end
  resume()
  return function()return finished,count end
end
local n,complete=0,0
local function consume(entry)
  n=n+1
  assert(entry.index==n and rawequal(raw[n],entry))
end
local function done() complete=complete+1 end
local finished=drive(function()f("",consume,done) end)
assert(not finished() and n==1000 and complete==0)
local observed
vim.schedule(function() observed=n end)
wait(finished,"coroutine not resumed")
assert(n==#raw and complete==1 and observed>=1000 and observed<#raw)
n,complete=0,0
finished=drive(function()f("",consume,done) end)
assert(not finished() and n==1000)
f:close()
wait(finished,"closed caller remained parked")
assert(n==1000 and complete==0)
n=0
f:_telescope_query("",consume,done)
assert(n==1000 and complete==0)
local replacement,once=0,0
f:_telescope_query("new",function(entry)
  replacement=replacement+1
  assert(entry==raw[replacement])
  return replacement==3503
end,function()once=once+1 end)
assert(replacement==1000 and not (once>0))
wait(function()return once==1 end,"replacement did not finish")
assert(n==1000 and complete==0 and replacement==3503)
local small=finders.new_table({1,2,3})
local now=false
small:_telescope_query("",function()end,function()now=true end)
assert(now)
n,complete=0,0
f("",consume,done)
assert(n==#raw and complete==1,"direct call should stay synchronous")
local weak=setmetatable({},{__mode="v"})
do
  local state={}
  weak[1]=state
  f:_telescope_query("",function(e)state[1]=e end,function()end)
  f:close()
end
local flushed=false
vim.schedule(function()flushed=true end)
wait(function()return flushed end,"pending page did not release")
collectgarbage("collect");collectgarbage("collect")
assert(not weak[1],"cancelled finder retained an obsolete listener")
print("PASS: 20,017-entry static paging, cooperative yield/resume, cancellation, replacement, early stop, immediate direct calls and listener GC")

-- One-shot caches count skipped entries. Unlike a static finder, the
-- scheduler runs *before* result 1,000 and every 1,000th result thereafter.
local cache=finders.new_oneshot_job({"seq","1","5001"},{entry_maker=function(s)
  local i=assert(tonumber(s))
  if i%11~=0 then return {value=i} end
end})
local function check(row)
  n=n+1
  if n%11==0 then assert(row==nil)
  else assert(row.index==n and row.value==n and rawequal(cache.results[n],row)) end
end
n,complete=0,0
cache("",check,done)
wait(function()return complete==1 end,"one-shot first pass timed out")
assert(n==5001)
n,complete=0,0
finished=drive(function()cache("again",check,done) end)
assert(not finished() and n==999 and complete==0)
wait(finished,"one-shot cached replay did not resume")
assert(n==5001 and complete==1)
n,complete=0,0
cache:_telescope_query("obsolete",check,done)
assert(n==999 and complete==0)
cache:close()
local fresh,completed=0,false
cache:_telescope_query("fresh",function(row)
  fresh=fresh+1
  assert(row==cache.results[fresh])
  return fresh==2000
end,function()completed=true end)
assert(fresh==999)
wait(function()return completed end,"one-shot replacement did not finish")
assert(fresh==2000 and n==999 and complete==0)
n,complete=0,0
cache("outer",function(row)
  check(row)
  if n==2 then
    local replayed,completed=0,false
    cache("inner",function(e) replayed=replayed+1;assert(e==cache.results[replayed]) end,function()completed=true end)
    assert(replayed==5001 and completed)
  end
end,done)
assert(n==2 and complete==0)
print("PASS: 5,001 one-shot entries, sparse cache, 999-row initial page, reentry, close and replacement")
