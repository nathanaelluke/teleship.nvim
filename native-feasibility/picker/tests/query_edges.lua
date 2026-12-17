-- Test-only exact reference and native traces through real picker windows.
local a, e = vim.api, vim.env
if not arg[1] then
  local script=vim.fn.fnamemodify(debug.getinfo(1,"S").source:sub(2),":p")
  local function observe(side)
    local tmp=vim.fn.tempname()
    local r=vim.system({vim.v.progpath,"--headless","-u","NONE","-i","NONE","-n","-l",script,side,tmp},
      {text=true,timeout=18000}):wait()
    assert(r.code==0 and r.signal==0,side..": "..r.stderr..r.stdout)
    local data=vim.json.decode(vim.fn.readfile(tmp)[1])
    vim.fn.delete(tmp)
    return data
  end
  local upstream,native=observe("reference"),observe("native")
  assert(vim.deep_equal(upstream,native),vim.inspect({upstream=upstream,native=native}))
  print("PASS: retained selection across result shrink and empty queries, reentrant filter/source, real empty grep preview")
  return
end
if arg[1]=="reference" then
  vim.opt.rtp:prepend(assert(e.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(e.UPSTREAM_DIR))
  vim.cmd("runtime plugin/telescope.lua")
else
  vim.opt.rtp:prepend(assert(e.TELESCOPE_NATIVE_RUNTIME))
end
vim.o.columns=160;vim.o.lines=48
require("telescope").setup{defaults={initial_mode="normal",sorting_strategy="ascending",history=false,cache_picker=false,
  preview={treesitter=false}}}
local pickers,b,actions,ast=require"telescope.pickers",require"telescope.builtin",require"telescope.actions",require"telescope.actions.state"
local result={}
local function await(fn,what) assert(vim.wait(4000,fn,3),what) end
local function current() return assert(ast.get_current_picker(a.nvim_get_current_buf())) end
local function value(p) local entry=p:get_selection();return entry and entry.value or false end
local function entry(v) return {display=v,value=v,ordinal=v} end
local function finder(fn)
  return setmetatable({close=function()end},{__call=function(_,q,out,done)
    for _,item in ipairs(fn(q))do out(item)end; done()
  end})
end
local function close(p)
  actions.close(p.prompt_bufnr)
  await(function()return not a.nvim_win_is_valid(p.prompt_win)end,"close")
  a.nvim_feedkeys("","x",false)
end
local A,B,C,D,G = entry("A"),entry("B"),entry("C"),entry("D"),entry("G")
local responses={[""]={A,B,C,D},short={C,A},empty={},again={G,C,D}}
for _,order in ipairs{"ascending","descending"}do
  for _,scroll in ipairs{"cycle","limit"}do
    for _,strategy in ipairs{"row","follow"}do
      local counter=0
      local p=pickers.new{finder=finder(function(q)return assert(responses[q],q)end),
        default_text="",default_selection_index=2,sorting_strategy=order,selection_strategy=strategy,
        scroll_strategy=scroll,on_complete={function()counter=counter+1 end}}
      p:find()
      await(function()return counter>0 end,"init")
      a.nvim_feedkeys("","x",false)
      p:set_selection(p:get_row(4))
      local observed={value(p)}
      for _,q in ipairs{"short","empty","again"}do
        local before=counter
        p:set_prompt(q)
        await(function()return counter>before end,q)
        -- On stock descending/limit with zero rows, a stale action entry
        -- can survive. Compare the recovered row, not its unsafe stale value.
        if q~="empty" then observed[#observed+1]={value(p), p:get_selection_row()} end
      end
      result[#result+1]=observed
      close(p)
    end
  end
end
local outer=finder(function(q)return{entry("old:"..q)}end)
local updated=finder(function(q)return{entry("new:"..q)}end)
local p
p=pickers.new{finder=outer,default_text="",on_input_filter_cb=function(q)
  if q=="outer" then p:set_prompt("inner");return {prompt="discarded",updated_finder=updated}end
end}
p:find()
await(function()return value(p)=="old:"end,"initial filter")
p:set_prompt("outer")
await(function()return value(p) and value(p):match(":inner$")end,"reentrant filter")
result[#result+1]={value(p),p:_get_prompt(),p.finder==updated}
close(p)
if vim.fn.executable("rg")==1 then
  local root=vim.fn.tempname().." source µ"
  vim.fn.mkdir(root,"p")
  local ok,err=xpcall(function()
    vim.fn.writefile({"needle","actual file bytes"},root.."/test # %.txt")
    b.live_grep{cwd=root,default_text="needle",layout_strategy="horizontal",layout_config={preview_cutoff=1}}
    local g=current()
    local function shown()
      return a.nvim_buf_get_lines(a.nvim_win_get_buf(g.preview_win),0,-1,false)
    end
    await(function()return g:get_selection() and shown()[2]=="actual file bytes"end,"grep preview")
    g:set_prompt("nothing-here")
    await(function()return g.manager:num_results()==0 and not g:get_selection()end,"empty grep query")
    -- The preview callback is scheduled by upstream after completion.
    vim.wait(125)
    result[#result+1]=shown()
    close(g)
  end,debug.traceback)
  vim.fn.delete(root,"rf")
  assert(ok,err)
end
vim.fn.writefile({vim.json.encode(result)},arg[2])
