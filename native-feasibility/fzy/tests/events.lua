local a = vim.api
local function eq(x,y)
  assert(vim.deep_equal(x,y),vim.inspect(x).." differs from "..vim.inspect(y))
end
local operators = require("telescope.operators")
assert(debug.getinfo(operators.run_operator).what=="C")
assert(not pcall(operators.run_operator,1))
operators.operator_callback()
local seen, opts = {}, {value=42}
a.nvim_buf_set_lines(0,0,-1,false,{"aa","bb","cc","dd","ee","ff"})
a.nvim_win_set_cursor(0,{2,0})
operators.run_operator(function(options)
  assert(options==opts)
  seen[#seen+1]={vim.fn.line("'["),vim.fn.line("']")}
end,opts)
assert(#seen==0)
collectgarbage()
a.nvim_feedkeys("2j","nx",false)
eq(seen,{{2,4}})
a.nvim_win_set_cursor(0,{1,0})
a.nvim_feedkeys(".","nx",false)
eq(seen,{{2,4},{1,3}})
local sentinel = {}
operators.run_operator(function() error(sentinel) end)
a.nvim_feedkeys("\27","nx",false)
for i=1,1000 do
  local ok,err=pcall(operators.operator_callback)
  assert(not ok and err==sentinel)
end
local debounce = require("telescope.debounce")
assert(not pcall(debounce.throttle_leading, 1, 10))
assert(not pcall(debounce.debounce_leading, function() end, 0))
for _, check in ipairs({
  { "throttle_leading", false, 1, 4 },
  { "throttle_trailing", false, 1, 4 }, { "throttle_trailing", true, 3, 5 },
  { "debounce_leading", false, 1, 4 },
  { "debounce_trailing", false, 3, 5 }, { "debounce_trailing", true, 1, 1 },
}) do
  local values = {}
  local call, timer = debounce[check[1]](function(...)
    assert(not vim.in_fast_event() and select("#", ...) == 3)
    local x, y, z = ...
    assert(y == nil and z == "tail")
    values[#values + 1] = x
  end, 10, check[2])
  for i = 1, 3 do call(i, nil, "tail") end
  assert(vim.wait(1000, function() return not timer:is_active() and #values > 0 end, 2))
  eq(values, { check[3] })
  for i = 4, 5 do call(i, nil, "tail") end
  assert(vim.wait(1000, function() return not timer:is_active() and #values > 1 end, 2))
  timer:close()
  eq(values, { check[3], check[4] })
end
local batches = 0
local identity = {}
local values = {}
for i=1,100 do values[i] = i%3==0 and identity or i end
local call,timer=debounce.debounce_trailing(function(...)
  assert(select("#",...)==102)
  for j=1,100 do assert(select(j,...)==values[j]) end
  batches=batches+1
end,5)
for i=1,100 do call(unpack(values,1,102)) end
collectgarbage()
assert(vim.wait(1000,function() return batches==1 end,2))
timer:close()
local echo,wait,record = a.nvim_echo, vim.wait, {}
a.nvim_echo=function(chunks) record[#record+1] = chunks[1][1] end
vim.wait=function() return wait(15,function() return false end,1) end
debounce.test_defer("tl",4)
wait(25,function() return false end,1)
a.nvim_echo,vim.wait=echo,wait
assert(#record==10,vim.inspect(record))
for i=1,5 do assert(vim.tbl_contains(record, "tl: "..i)) end
print("PASS: native operator with repeat, 1000 protected failures, six timer policies, test_defer, 102-argument debounce")
