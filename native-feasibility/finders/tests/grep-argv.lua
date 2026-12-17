-- Native public search only; no upstream runtime, command stubs or shell.
local api,fn=vim.api,vim.fn
local b=require("telescope.builtin")
local tel=require("telescope")
local cfg=require("telescope.config")
local dir=fn.tempname()
fn.mkdir(dir.."/scope | ü","p")
local path="scope | ü/- test.txt"
fn.writefile({"π token token","42:first","literal.*","literalXYZ","-ls; $HOME | [x]"},dir.."/"..path)
fn.writefile({"TOKEN"},dir.."/top.md")
fn.writefile({"unrelated"},dir.."/other.txt")
local alt=dir.."/rg wrapper | $name"
assert(vim.uv.fs_symlink(fn.exepath("rg"),alt))
local system=vim.system
local cmds={}
vim.system=function(argv,...)
  cmds[#cmds+1]=vim.deepcopy(argv)
  return system(argv,...)
end
local count=0
local function eq(a,c,label)
  assert(vim.deep_equal(a,c),(label or "mismatch")..": "..vim.inspect(a).." vs "..vim.inspect(c))
end
local function open(kind,needle,opts)
  local args=vim.tbl_extend("force",{cwd=dir,disable_devicons=true,initial_mode="normal",sorting_strategy="ascending",
    previewer=false,cache_picker=false},opts or {})
  args[kind=="live_grep" and "default_text" or "search"]=needle
  assert(select("#",b[kind](args))==0,"public grep exposed an internal picker")
  local p=assert(require("telescope.actions.state").get_current_picker(api.nvim_get_current_buf()))
  assert(vim.wait(8000,function()return p._complete or p.error end,3),vim.inspect(cmds[#cmds]))
  assert(not p.error,vim.inspect(p.error))
  count=count+1
  return p,p:get_selection(),cmds[#cmds]
end
local function names(p)
  local rows={}
  for entry in p.manager:iter()do rows[#rows+1]=entry.filename end
  table.sort(rows)
  return rows
end
local function verify()
  local defaults={alt,"--vimgrep","--case-sensitive","--sort","path"}
  tel.setup({defaults={vimgrep_arguments=defaults},pickers={live_grep={vimgrep_arguments={alt,"--vimgrep","-i","-g*.md"}}}})
  local p,e,args=open("live_grep","token")
  eq(args,{alt,"--vimgrep","-i","-g*.md","--","token"},"configured picker vector")
  assert(e and e.filename=="top.md" and e.col==1 and e.lnum==1)
  p:close()
  p,e,args=open("grep_string","token")
  eq(args,{alt,"--vimgrep","--case-sensitive","--sort","path","--","token"},"configured defaults")
  assert(e and e.filename==path and e.col==4 and e.lnum==1 and p.manager:num_results()==2)
  p:close()
  eq(defaults,{alt,"--vimgrep","--case-sensitive","--sort","path"})
  eq(cfg.values.vimgrep_arguments,defaults)
  for _,kind in ipairs({"live_grep","grep_string"}) do
    local args0={alt,"--vimgrep","--case-sensitive"}
    local user_extra={"--fixed-strings"}
    local calls=0
    p,e,args=open(kind,"-ls; $HOME | [x]",{vimgrep_arguments=args0,search_dirs={path},additional_args=function(o)
      calls=calls+1
      eq(o.cwd,dir)
      return user_extra
    end})
    eq(args,{alt,"--vimgrep","--case-sensitive","--fixed-strings","--","-ls; $HOME | [x]",path},"per-call literal")
    assert(calls==1 and e and e.filename==path and e.col==1 and e.lnum==5 and e.text=="-ls; $HOME | [x]")
    if kind=="live_grep" then
      p:set_prompt("literal.*")
      assert(vim.wait(5000,function()return p._complete and p:get_selection() and p:get_selection().lnum==3 end,3))
      assert(p.manager:num_results()==1 and calls==1)
    end
    p:close()
    eq(args0,{alt,"--vimgrep","--case-sensitive"})
    eq(user_extra,{"--fixed-strings"})
    for _,flags in ipairs({{"--files-with-matches"},{"-il"},{"--files-without-match"},{"--files-with-matches","--null"}}) do
      p,e,args=open(kind,"token",{vimgrep_arguments=args0,additional_args=flags})
      local expected=flags[1]=="--files-without-match" and {"other.txt","top.md"} or
        (flags[1]=="-il" and {path,"top.md"} or {path})
      table.sort(expected)
      eq(names(p),expected,"filename-only mode")
      assert(e and not e.col and not e.lnum and e.text=="")
      p:close()
    end
    for _,flag in ipairs({"-iv","--invert-match"}) do
      p,e,args=open(kind,"token",{vimgrep_arguments=args0,search_dirs={path},additional_args={flag}})
      assert(e and e.filename==path and e.lnum==2 and e.col==nil and e.text=="42:first",vim.inspect(e))
      p:close()
    end
    local plain={fn.exepath("grep"),"-nH","-E"}
    p,e,args=open(kind,"token",{vimgrep_arguments=plain,search_dirs={path}})
    eq(args,{plain[1],"-nH","-E","--","token",path})
    assert(e and e.filename==path and e.lnum==1 and e.col==nil and e.text=="π token token")
    p:close()
    p,e,args=open(kind,"token",{vimgrep_arguments={alt,"--json"},search_dirs={path}})
    assert(e and e.filename==path and e.col==4 and e.text=="π token token")
    p:close()
    local raw={}
    p,e,args=open(kind,"token",{vimgrep_arguments=plain,search_dirs={path},entry_maker=function(...)
      assert(select("#",...)==1)
      raw[#raw+1]=(...)
      return {value=(...),display=(...),ordinal=(...)}
    end})
    eq(raw,{path..":1:π token token"})
    assert(e.value==raw[1])
    p:close()
  end
  p,e,args=open("grep_string","literal.*",{vimgrep_arguments={alt,"--vimgrep"},search_dirs={path}})
  eq(args,{alt,"--vimgrep","--",[[literal\.\*]],path})
  assert(e and e.lnum==3 and p.manager:num_results()==1)
  p:close()
  local stock={"rg","--color=never","--no-heading","--with-filename","--line-number","--column","--smart-case"}
  local ambiguous="note:12:3:xx.lua"
  fn.writefile({"π: term extra"},dir.."/"..ambiguous)
  for _,kind in ipairs({"live_grep","grep_string"}) do
    for _,rule in ipairs({
      {{"--replace=VALUE"},"π VALUE VALUE",1},
      {{"-rREPLACE"},"π REPLACE REPLACE",1},
      {{"-r","-v"},"π -v -v",1},
      {{"-io"},"token",2},
      {{"--only-matching"},"token",2},
      {{"-iorWORD"},"WORD",2},
      {{"--vimgrep"},"π token token",2},
    }) do
      p,e,args=open(kind,"token",{vimgrep_arguments=stock,additional_args=rule[1],search_dirs={path}})
      assert(not vim.tbl_contains(args,"--json"),"overrode output flag: "..vim.inspect(args))
      assert(e and e.filename==path and e.lnum==1 and e.col==4 and e.text==rule[2] and p.manager:num_results()==rule[3],
        vim.inspect({args,e and e.text,e and e.col,p.manager:num_results()}))
      p:close()
    end
    for _,mode in ipairs({{alt,"--vimgrep"},{alt,"--vimgrep","-v"},{alt,"--json","-v"},{fn.exepath("grep"),"-nH"}}) do
      local invert=mode[3]=="-v"
      local with_col=mode[2]=="--vimgrep" and not invert
      p,e,args=open(kind,invert and "zzz" or "term",{vimgrep_arguments=mode,search_dirs={ambiguous}})
      assert(e and e.filename==ambiguous and e.lnum==1 and e.col==(with_col and 5 or nil) and e.text=="π: term extra",
        vim.inspect({args,e and e.filename,e and e.lnum,e and e.col,e and e.text}))
      assert(e.path==dir.."/"..ambiguous)
      p:close()
    end
  end
  local raw_name="raw"..string.char(255)..".txt"
  local raw_line="π: match "..string.char(254).." here"
  fn.writefile({raw_line},dir.."/"..raw_name)
  for _,cmd in ipairs({{"rg","--vimgrep","--text"},{"rg","--json","--text"}}) do
    p,e,args=open("live_grep","match",{vimgrep_arguments=cmd,search_dirs={raw_name}})
    assert(e and e.filename==raw_name and e.path==dir.."/"..raw_name and e.col==5 and e.text==raw_line)
    p:close()
  end
  local old=vim.notify
  local missing
  vim.notify=function(text,level)missing={text,level}end
  local n=#cmds
  local win=api.nvim_get_current_win()
  local none=b.live_grep({vimgrep_arguments={"no-program-by-that-name-23921"}})
  vim.notify=old
  assert(not none and missing and missing[2]==vim.log.levels.ERROR and #cmds==n and api.nvim_get_current_win()==win)
end
local ok,err=xpcall(verify,debug.traceback)
vim.system=system
fn.delete(dir,"rf")
assert(ok,err)
print(("PASS: %d public searches, custom executable, default + per-picker + call argv, plain and JSON, invert, files, NUL, missing executable"):format(count))
