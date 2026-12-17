-- External regression fixture. Run the same public calls in two clean
-- Neovim processes; never load the Lua reference and Ship together.
local env=vim.env
local reference=env.TELESCOPE_AUDIT_PHASE=='reference'
local oracle=assert(env.TELESCOPE_AUDIT_ORACLE)..'.behavior'
if reference then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd.runtime('plugin/telescope.lua')
else
  vim.opt.rtp:prepend(assert(env.TELESCOPE_AUDIT_RUNTIME))
end
local t=require'telescope';t.setup{}
local results={}
local function rec(group,label,obj)
  local code=vim.inspect(obj,{newline='',indent='',process=function(x) if type(x)=='function' then return '<fn>'end;return x end})
  results[#results+1]=group..'\t'..label..'\t'..code
end
local function test(group,label,fn,...)
  local ok,a,b,c=pcall(fn,...)
  rec(group,label,ok and {ok,a,b,c} or {false})
end
local state=require'telescope.state'
local actions=require'telescope.actions.state'
for _,key in ipairs({'edit','select_default','horizontal','vertical','tab','edit_vsplit','none'}) do
 test('select-key',key,actions.select_key_to_edit_key,key)
end
for _,key in ipairs({31,32,'hi',-1,0}) do
 local token={val=key}
 state.set_status(key,token)
 state.set_global_key(key,token)
 rec('state',tostring(key),{state.get_status(key)==token,state.get_global_key(key)==token})
end
local active=state.get_existing_prompt_bufnrs();table.sort(active)
rec('state','active',active)
for _,key in ipairs({31,32,'hi',-1,0}) do state.clear_status(key);state.set_global_key(key,nil) end
local list=require'telescope.algos.linked_list'
local multi=require'telescope.pickers.multi'
local candidates={}
for i=1,16 do candidates[i]={label='item'..i} end
for _,track in ipairs({false,1,2,5,12}) do
 local l=list:new{track_at=track}
 for i=1,50 do
  if i%3==0 then l:prepend(i) else l:append(i)end
  rec('linked',tostring(track)..':'..i,{l.size,l.tracked,l.head.item,l.tail.item})
 end
end
local m=multi:new()
local alt=multi:new()
for i=1,150 do
 local which=i%3==0 and alt or m
 local k=candidates[1+(i*83%#candidates)]
 if i%5==1 then which:add(k) elseif i%5==2 then which:drop(k) else which:toggle(k) end
 rec('multi',i,{which:is_selected(k),which:get()})
end
local cmd=require'telescope.command'
for _,key in ipairs({'ignore_symbols','sections','show_line','preview','layout_config','wrap_results','cwd','find_command','sorting_strategy','path_display','hidden','initial_mode'})do
 for _,value in ipairs({'1','-3','false','true','falsey','{}','[]','""','{"a":"b"}','["a","b"]','x,y,z','term','=','nil'})do
  local opts={[key]=value}
  local ok=pcall(cmd.convert_user_opts,opts)
  if key=='preview' and value=='false' then
    -- Named command-policy difference. The pinned parser discards this
    -- explicit boolean via "false or nil"; the port retains it.
    assert(ok)
    if reference then assert(opts.preview==nil) else assert(opts.preview==false) end
    rec('command',key..'='..value,'checked explicit preview policy')
  else
    rec('command',key..'='..value,{ok,opts})
  end
 end
end
local themes=require'telescope.themes'
for _,theme in ipairs({'dropdown','cursor','ivy'}) do
 for i,opts in ipairs({{},{prompt_title='test',layout_config={prompt_position='bottom'}},{layout_strategy='vertical',previewer=false},{layout_config={width=0.7,height=20},prompt_prefix='➤ '}})do
 test('theme',theme..i,themes['get_'..theme],opts)
 end
end
local resolve=require'telescope.config.resolve'
for _,name in ipairs({'resolve_width','resolve_height'}) do
 for i,val in ipairs({false,true,0,1,-1,0.45,0.99,2,12,92,1.75,{min=4,0.7},{max=12,0.7},{padding=1},{padding=0.5},function(_,a,b)return a+b end}) do
  for _,wh in ipairs({{140,42},{80,23},{28,9}})do
   test('resolve',name..':'..i..':'..wh[1],function()return resolve[name](val)({},wh[1],wh[2]) end)
  end
 end
end
for _,anchor in ipairs({'N','S','E','W','NW','SE','SW','NE','CENTER','NORTHEAST'})do
 for i,pad in ipairs({0,2,0.5,{1,2}})do test('anchor',anchor..i,resolve.resolve_anchor_pos,anchor,41,9,120,40,pad)end
end
local fzy=require'telescope.algos.fzy'
local dist=require'telescope.algos.string_distance'
local words={'','a','ab','AB','Hello World','hL','src/foo.c','λ','你好','a\0b','\255abc','file12','README.md','A-B 🐣','/tmp/MY_FILE.c'}
for i,x in ipairs(words) do
 for j,y in ipairs(words)do
  test('distance',i..':'..j,dist,x,y)
  test('has_match',i..':'..j,fzy.has_match,x,y)
  if fzy.has_match(x,y)then
   test('score',i..':'..j,fzy.score,x,y)
   test('positions',i..':'..j,fzy.positions,x,y)
  end
 end
end
local job=require'telescope.async_job'
for i,opts in ipairs({{'printf'},{'echo','hi'},{command='sh',args={'-c','true'}},{command='echo',env={A='1',B=false,['C']='hi', [1]='ENV=a'}},{command='echo',cwd='/'},{'nonexistent',skip_validation=true}})do
 test('convert_opts',i,function()
   local name,options=job.convert_opts(opts)
   if options.env then table.sort(options.env) end
   return name,options
 end)
end
rec('defaults-help','text',vim.fn.sha256(t.__format_setup_keys and t.__format_setup_keys() or ''))
if reference then
  local out=assert(io.open(oracle,'wb'))
  out:write(vim.mpack.encode(results))
  out:close()
else
  local inp=assert(io.open(oracle,'rb'))
  local expected=vim.mpack.decode(inp:read('*a'))
  inp:close()
  assert(#expected==#results,'different number of behavior records')
  local failed=0
  for i,row in ipairs(expected) do
    if row~=results[i] then
      if failed<12 then io.stderr:write(('expected: %s\nreceived: %s\n'):format(row,results[i])) end
      failed=failed+1
    end
  end
  assert(failed==0,('%d mismatches across %d observations'):format(failed,#expected))
  for key in pairs(package.loaded) do assert(not key:match('^plenary%.'),'unexpected dependency: '..key) end
  print(('PASS public behavior: %d matching traces and one deliberate difference (explicit preview=false)'):format(#results-1))
end
