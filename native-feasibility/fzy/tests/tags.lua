-- Capture the public picker contract while using the real native modules
-- for commands, settings, make_entry, row formatting, sorters and previews.
local api = vim.api
local t = vim.env.INTEGRATED_TAGS and require("telescope.builtin") or require("telescope._builtin_options").wrap(require("test_tags"))
assert(debug.getinfo(t.tags).what=="C")
local telescope = require("telescope")
telescope.setup({pickers={tags={show_kind=true}}})
local temp = vim.fn.tempname()
local main = temp .. "/main file.lua"
vim.fn.mkdir(temp .. "/nested", "p")
vim.o.columns, vim.o.lines = 148, 48
local function eq(a,b,description)
  assert(vim.deep_equal(a,b),(description or "") .. ": " .. vim.inspect(a) .. " != " .. vim.inspect(b))
end
local function options(extra)
  return vim.tbl_extend("force", { previewer = false, initial_mode = "normal" }, extra or {})
end
local captured
local function capture(name,opts)
  captured=nil
  local n=select("#",t[name](opts))
  if vim.env.INTEGRATED_TAGS then assert(n==0,name.." leaked a picker result") end
  return assert(captured, "no picker was constructed for "..name)
end
package.loaded["telescope.pickers"] = { new=function(opts, spec)
  assert(type(spec.on_select)=="function" and debug.getinfo(spec.on_select).what=="C")
  assert(type(spec.sorter.score)=="function" and (#spec.entries>0 or opts.finder))
  return { opts=opts, rows=spec.entries, spec=spec, find=function(p) captured=p; p.found=true end }
end }
local function choose(p, predicate, command)
  assert(p and p.found)
  for _,row in ipairs(p.rows) do
    if predicate(row) then
      p.spec.on_select(row,"",p,command or "edit")
      return row
    end
  end
  error("missing selection: " .. vim.inspect(p.rows))
end
local function render(row)
  if type(row.display)=="function" then return row:display() else return row.display end
end
local function test()
  local lines = {"local counter = 1", "function go(path)", '  print("/tmp/a[42]*~")', "end", "local marker = 1"}
  vim.fn.writefile(lines, main)
  vim.fn.writefile({"-- comment","local other = 42"},temp.."/other.lua")
  local records={
    "!_TAG_FILE_FORMAT\t2\t/extended format/",
    'go\tmain file.lua\t/^function go(path)$/;"\tf\tkind:function\tline:2',
    'print\tmain file.lua\t/^  print("\\/tmp\\/a[42]*~")$/;"\tx',
    'marker\t./main file.lua\t?^local marker = 1$?;"\tkind:variable',
    "other\tother.lua\t2",
    "bad\tother.lua\t:lua vim.g.untrusted_ctags_executed = true",
    "malformed", "",
  }
  vim.fn.writefile(records,temp.."/tags")
  api.nvim_cmd({cmd="edit",args={main}}, {})
  local buf=api.nvim_get_current_buf()
  vim.bo[buf].filetype="lua"
  local p=capture("current_buffer_tags",options({cwd=temp,ctags_file="tags",only_sort_tags=true,path_display={}}))
  assert(p.spec.prompt_title=="Current Buffer Tags")
  eq(#p.rows,3)
  for _,row in ipairs(p.rows) do
    assert(row.path==main and row.ordinal==row.tag and not render(row):find("main file.lua",1,true),vim.inspect(row))
  end
  choose(p,function(row) return row.tag=="print" end)
  eq(api.nvim_win_get_cursor(0)[1],3,"literal forward jump")
  local back=capture("tags",options({cwd=temp,ctags_file="tags",show_kind=false,show_line=false}))
  eq(#back.rows,4)
  for _,row in ipairs(back.rows) do assert(not row.kind and not render(row):find("marker = 1",1,true)) end
  choose(back,function(row) return row.tag=="marker" end)
  eq(api.nvim_win_get_cursor(0)[1],5,"literal backward jump")
  vim.bo[buf].tags=temp.."/tags"
  local saved=vim.fn.getcwd()
  api.nvim_cmd({cmd="lcd",args={vim.fs.dirname(temp)},magic={file=false,bar=false}}, {})
  assert(vim.fn.tagfiles()[1]==vim.fs.basename(temp).."/tags")
  local relative=capture("tags",options({cwd=temp}))
  eq(#relative.rows,4,"relative tagfiles against an explicit picker cwd")
  api.nvim_cmd({cmd="lcd",args={saved},magic={file=false,bar=false}}, {})
  local auto=capture("tags",{})
  assert(auto.spec.previewer and type(auto.spec.previewer.preview)=="function")
  choose(auto,function(row) return row.tag=="other" end,"vsplit")
  eq(api.nvim_buf_get_name(0),temp.."/other.lua")
  eq(api.nvim_win_get_cursor(0)[1],2)
  eq(#api.nvim_list_wins(),2)
  vim.cmd.close()
  assert(not vim.g.untrusted_ctags_executed)
  for _,command in ipairs({"drop","tab drop","split","tabedit","vsplit"}) do
    local before=api.nvim_get_current_win()
    choose(auto,function(row) return row.tag=="go" end, command)
    assert(api.nvim_buf_get_name(0)==main,command..": "..api.nvim_buf_get_name(0))
    assert(api.nvim_win_get_cursor(0)[1]==2)
    if command=="drop" or command=="tab drop" then
      assert(api.nvim_get_current_win()==before)
    else
      assert(api.nvim_get_current_win()~=before)
      vim.cmd.close()
    end
  end
  local duplicate="  const int costs[] = { 9, 8, 7 }; // trailing $"
  vim.fn.writefile({duplicate,"",duplicate,""},temp.."/normal.cpp")
  local generated={"!_TAG_OUTPUT_MODE\tu-ctags\t/u-ctags or e-ctags/"}
  for i=1,520 do generated[#generated+1]="!_TAG_UNUSED\tvalue\t/pseudo/" end
  generated[#generated+1]='costs\t./normal.cpp\t3;/^  const int costs[] = { 9, 8, 7 }; \\/\\/ trailing \\$$/;"\tkind:variable\tline:3'
  generated[#generated+1]='\\x21costs\t./normal.cpp\t2;?^  const int costs[] = { 9, 8, 7 }; // trailing \\$$?;"\tvariable\tline:2'
  vim.fn.writefile(generated,temp.."/generated.tags")
  local variants=capture("tags",options({cwd=temp,ctags_file={"generated.tags","tags"}}))
  eq(#variants.rows,6)
  choose(variants,function(r) return r.tag=="costs" end)
  eq(api.nvim_win_get_cursor(0)[1],3,"correct duplicate")
  choose(variants,function(r) return r.tag=="!costs" end)
  eq(api.nvim_win_get_cursor(0)[1],1,"backward stale hint")
  api.nvim_set_current_buf(buf)
  local custom, count = {filename="main file.lua", ordinal="custom", display="custom"},0
  local supplied=capture("tags",options({cwd=temp,ctags_file="tags",entry_maker=function(line)
    count=count+1
    if line:sub(1,2)=="go" then return custom end
  end}))
  assert(supplied.rows[1]==custom and custom.path==main and count==#records)
  local ts=capture("treesitter",options({ignore_symbols="PARAMETER",symbol_highlights={["function"]="Function"}}))
  eq(#ts.rows,3,"Lua captures")
  for _,r in ipairs(ts.rows) do assert(type(render(r))=="string") end
  choose(ts,function(row) return row.kind=="function" end)
  eq(api.nvim_win_get_cursor(0),{2,9},"byte cursor")
  local selected=capture("treesitter",options({symbols={"Parameter"},show_line=false}))
  eq(#selected.rows,1)
  assert(selected.rows[1].text=="path" and not render(selected.rows[1]):find("2:",1,true))
  local filtered=capture("treesitter",options({}))
  local sorter=filtered.spec.sorter
  sorter:_start(":function:go")
  local kept={}
  for _,row in ipairs(filtered.rows) do
    sorter:score(":function:go",row,function(_,r) kept[#kept+1]=r.text end,function() end)
  end
  eq(kept,{"go"},"tree prefilter")
  vim.treesitter.query.set("lua","locals",[[
    (function_declaration name: (identifier) @local.definition.custom)
    (identifier) @local.reference
  ]])
  local installed=assert(capture("treesitter",options({symbols="custom"})))
  eq(#installed.rows,1)
  eq(installed.rows[1].kind,"custom")
  local json='[["★","star, colon:"],["\\uD83D\\uDE00","grin"],["β","beta",{"group":"greek"}]]'
  vim.fn.writefile({json},temp.."/nested/test-symbols.json")
  vim.fn.writefile({'[["x","unselected"]]'},temp.."/ignored.json")
  api.nvim_win_set_cursor(0,{1,0})
  local syms=assert(capture("symbols",options({symbol_path=temp,sources={"test%-symbols"}})))
  eq(#syms.rows,3)
  assert(syms.rows[3].value[3].group=="greek")
  choose(syms,function(row) return row.value[1]=="😀" end)
  assert(vim.wait(1000,function() return api.nvim_buf_get_lines(buf,0,1,false)[1]=="l😀ocal counter = 1" end,5))
  local types=capture("filetypes",options({default_text="markdown"}))
  choose(types,function(row) return row.value=="markdown" end)
  eq(vim.bo[buf].filetype,"markdown")
  -- Large indexes should yield and survive cancellation, rapid requery,
  -- long lines crossing multiple reads and a change in tag escaping mode.
  local lines = {"!_TAG_OUTPUT_MODE\tu-ctags\t/extended/", "!_TAG_TEST\tx\t"..("x"):rep(150000)}
  local N = vim.env.SHIP_GC and 300 or 3000
  for i=1,N do lines[#lines+1]="\\x21name"..i.."\tmain file.lua\t4;\"\tkind:function\tline:4" end
  local f=assert(io.open(temp.."/large.tags","wb"))
  f:write(table.concat(lines,"\r\n"))
  f:close()
  local bulk=capture("tags",options({cwd=temp,ctags_file={"large.tags","tags"}}))
  local finder=assert(bulk.opts.finder)
  local stale=0
  finder("",function(row) stale=stale+1 end,function() error("stale completion") end)
  finder:close()
  vim.wait(15,function() return false end,1)
  assert(stale==0 and #finder.results==0)
  local seen, done, ticks = {},0,0
  local function emit(row)
    seen[#seen+1]=row
    assert(row.index==#seen)
  end
  local function complete() done=done+1 end
  finder("a",function()
    stale=stale+1
    finder("ab",emit,complete)
    return true
  end,function() error("old completion") end)
  local function count_ticks() ticks=ticks+1; if done==0 then vim.schedule(count_ticks) end end
  vim.schedule(count_ticks)
  assert(vim.wait(15000,function() return done==1 end,2),"no tag finder completion")
  assert(stale==1 and ticks>1 and #seen==N+4, vim.inspect({stale,ticks,#seen}))
  for i=1,N do assert(seen[i].tag=="!name"..i and seen[i].path==main) end
  assert(seen[N+1].tag=="go" and seen[N+4].tag=="other")
  local first=seen[1]
  seen={}
  finder("abc",emit,complete)
  assert(vim.wait(15000,function() return done==2 end,2))
  assert(#seen==N+4 and seen[1]==first)
  finder.close()
  local failed={}
  for i=1,200 do
    local ok,err=pcall(t.tags,options({cwd=temp,entry_maker=function() error(failed) end}))
    assert(not ok and err==failed)
  end
end
local ok,err=xpcall(test,debug.traceback)
vim.fn.delete(temp,"rf")
assert(ok,err)
print("PASS: five native sources, literal tag navigation, universal mode, duplicate/stale hints, real treesitter prefilter, symbol insertion and filetypes")
