-- A single 64 KiB libuv read can contain thousands of matches. A keypress
-- scheduled on the first match must interrupt that read, not wait for EOF.
vim.opt.rtp:prepend(assert(vim.env.SHIP_FINDER_NATIVE))
local f=require("telescope.finders")
local done,old,current,deferred=0,0,0,false
local finder=f.new_job(function(prompt)
  if prompt=="old" then return {"seq","1","20000"} end
  return {"printf","next\\n"}
end)
finder("old",function(e)
  old=old+1
  assert(e.value==tostring(old))
  if old==1 then
    vim.schedule(function()
      deferred=true
      finder("new",function(row)
        assert(row.value=="next")
        current=current+1
      end,function()done=done+1 end)
    end)
  end
end,function()error("old query must not complete") end)
assert(vim.wait(8000,function()return done==1 end,1),"replacement never finished")
assert(old>=1 and old<=1024 and current==1 and deferred,"unbounded callback batch: "..old)
finder:close()
print("PASS: interruption after "..old.." of 20,000 matches in a buffered subprocess")

-- Multi-page reads must retain all bytes in order even when the process
-- exits before its final editor callback gets a chance to run.
local total=50050
local stream=f.new_oneshot_job({"seq","1",tostring(total)},{entry_maker=function(s)return {value=tonumber(s)}end})
local seen,finished=0,0
stream("",function(row)
  seen=seen+1
  assert(row.index==seen and row.value==seen)
end,function()finished=finished+1 end)
assert(vim.wait(vim.env.SHIP_GC=="stress" and 120000 or 12000,function()return finished>0 end,1))
assert(seen==total and #stream.results==total and finished==1)
print("PASS: 50,050 ordered streamed rows, no truncation, single completion")
