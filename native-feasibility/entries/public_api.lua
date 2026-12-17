-- Black-box API contract. No oracle modules are on the native runtimepath.
-- Capture public key paths and primitives, then look up those same paths
-- (including inherited entries) in a new process. Native additions are fine.
local env=vim.env
local reference=env.TELESCOPE_AUDIT_PHASE=='reference'
local oracle=assert(env.TELESCOPE_AUDIT_ORACLE)
local info={modules={},fields={},instances={},aliases={}}
if reference then
  vim.opt.runtimepath:prepend(assert(env.PLENARY_DIR))
  vim.opt.runtimepath:prepend(assert(env.UPSTREAM_DIR))
  local dir=env.UPSTREAM_DIR..'/lua/'
  for _,file in ipairs(vim.fn.glob(dir..'telescope/**/*.lua',false,true)) do
    local module=file:sub(#dir+1):gsub('%.lua$',''):gsub('/init$',''):gsub('/','.')
    info.modules[#info.modules+1]=module
  end
  table.sort(info.modules)
  assert(#info.modules==55,'Expected 55 modules in the pinned reference')
  vim.cmd.runtime('plugin/telescope.lua')
else
  vim.opt.runtimepath:prepend(assert(env.TELESCOPE_AUDIT_RUNTIME))
  assert(vim.fn.globpath(vim.o.runtimepath,'lua/telescope/init.lua')=='')
  assert(vim.fn.globpath(vim.o.runtimepath,'lua/plenary/path.lua')=='')
  local f=assert(io.open(oracle,'rb'))
  info=vim.mpack.decode(f:read('*a')); f:close()
end
require('telescope').setup({})
local loaded={}
for _,name in ipairs(info.modules) do loaded[name]=require(name) end

local function shape(obj)
  local kind=type(obj)
  if kind=='table' then
    local mt=getmetatable(obj)
    if type(mt)=='table' and type(rawget(mt,'__call'))=='function' then return 'callable' end
  end
  return kind
end
local function add(list,path,value,primitives)
  local row={path=path,kind=shape(value)}
  if primitives and (row.kind=='number' or row.kind=='boolean' or row.kind=='string') then row.value=value end
  list[#list+1]=row
end
local function extend(path,name)
  local t={unpack(path)}
  t[#t+1]=name
  return t
end
local function inspect(path,obj,depth,visited)
  add(info.fields,path,obj,true)
  if depth>=10 or type(obj)~='table' or visited[obj] then return end
  visited[obj]=true
  for key,v in next,obj do
    if type(key)=='number' or type(key)=='string' then inspect(extend(path,key),v,depth+1,visited) end
  end
  visited[obj]=nil
end
local function fn()return {}end
local cases,cleanup={},{}
local function create(label,value,release)
  cases[label]=value
  if release then cleanup[#cleanup+1]=function()release(value)end end
end
local f=require('telescope.finders')
create('finders.new_table',f.new_table{'entry'})
create('finders.new_job',f.new_job(fn))
create('finders.new_dynamic',f.new_dynamic{fn=fn})
create('finders.new_oneshot_job',f.new_oneshot_job{'rg','--version'})
local pr=require('telescope.previewers')
create('previewers.new',pr.new{title='Title',dyn_title='dynamic',preview_fn=fn,teardown=fn,
  scroll_fn=fn,scroll_horizontal_fn=fn,send_input=fn,setup=fn})
create('previewers.vim_buffer_cat',pr.vim_buffer_cat.new{})
create('previewers.cat',pr.cat.new{})
for _,name in ipairs({'NullPipe','ChunkPipe','LinesPipe','ErrorPipe'}) do
  create(name,require('telescope.async_job')[name](),function(p)p:close()end)
end
for _,name in ipairs({'get_fzy_sorter','get_generic_fuzzy_sorter','get_fuzzy_file','empty','get_levenshtein_sorter'}) do
  create('sorters.'..name,require('telescope.sorters')[name]({}))
end
create('history',require('telescope.actions.history').new{init=fn,reset=fn,append=fn})
create('manager',require('telescope.entry_manager'):new(10,fn,{}))
create('linked_list',require('telescope.algos.linked_list'):new({}))
create('pickers',require('telescope.pickers').new({}, {finder=f.new_table{'entry'}}))
create('multi',require('telescope.pickers.multi'):new())
create('highlights',require('telescope.pickers.highlights').new({}))

if reference then
  local groups={}
  for _,name in ipairs(info.modules) do inspect({name},loaded[name],0,{}) end
  for _,field in ipairs(info.fields) do
    local path=field.path
    do
      local obj=loaded[path[1]]
      for k=2,#path do obj=obj[path[k]] end
      if type(obj)=='table' or type(obj)=='function' then
        groups[obj]=groups[obj] or {}
        local list=groups[obj]
        for _,sibling in ipairs(list) do info.aliases[#info.aliases+1]={path,sibling} end
        list[#list+1]=path
      end
    end
  end
  -- A nil default will not be enumerated by pairs; it is observable by
  -- extensions using "or fallback" and should not become an empty list.
  add(info.fields,{'telescope.config','values','file_ignore_patterns'},require('telescope.config').values.file_ignore_patterns,true)
  for label,obj in pairs(cases) do
    local keys,visited={},{}
    local function scan(tbl)
      if type(tbl)~='table' or visited[tbl] then return end
      visited[tbl]=true
      for k in next,tbl do if type(k)=='string' then keys[k]=true end end
      local mt=getmetatable(tbl)
      if type(mt)=='table' then scan(rawget(mt,'__index')) end
    end
    scan(obj)
    add(info.instances,{label},obj,false)
    for name in pairs(keys) do add(info.instances,{label,name},obj[name],true) end
  end
  local out=assert(io.open(oracle,'wb'))
  out:write(vim.mpack.encode(info));out:close()
else
  local errors={}
  local function lookup(root,path)
    local current=root
    for _,segment in ipairs(path) do current=current[segment] end
    return current
  end
  local function check(root,field)
    local ok,actual=pcall(lookup,root,field.path)
    local name=table.concat(field.path,'/')
    if not ok then errors[#errors+1]=name..': lookup failed: '..tostring(actual)
    elseif shape(actual)~=field.kind then errors[#errors+1]=name..': expected '..field.kind..', got '..shape(actual)
    elseif field.value~=nil and actual~=field.value then errors[#errors+1]=name..': mismatched primitive value' end
  end
  for _,field in ipairs(info.fields) do check(loaded,field) end
  for _,field in ipairs(info.instances) do check(cases,field) end
  for _,pair in ipairs(info.aliases) do
    if not rawequal(lookup(loaded,pair[1]),lookup(loaded,pair[2])) then
      errors[#errors+1]='alias: '..table.concat(pair[1],'/')..' ~= '..table.concat(pair[2],'/')
    end
  end
  table.sort(errors)
  for _,release in ipairs(cleanup) do release() end
  for key in pairs(package.loaded) do assert(not key:match('^plenary%.'),'unexpected dependency: '..key) end
  local scope=('%d modules; %d public paths; %d constructor fields across %d objects; %d shared references')
    :format(#info.modules,#info.fields,#info.instances,vim.tbl_count(cases),#info.aliases)
  if #errors>0 then
    io.stderr:write(table.concat(errors,'\n')..'\n')
    error(('%d mismatches (%s)'):format(#errors,scope))
  end
  print('PASS native public surface: '..scope)
  return
end
for _,release in ipairs(cleanup) do release() end
