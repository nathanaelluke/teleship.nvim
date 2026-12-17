-- The reference wrappers apply picker config, then look up the current
-- implementation by module/key. A cached public function must still see
-- replacements installed later by extensions.
local env=vim.env
local reference=env.TELESCOPE_AUDIT_PHASE=='reference'
if reference then
  vim.opt.rtp:prepend(assert(env.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(env.UPSTREAM_DIR))
  vim.cmd.runtime('plugin/telescope.lua')
else
  vim.opt.rtp:prepend(assert(env.TELESCOPE_AUDIT_RUNTIME))
end
local api=vim.api
local builtin=require('telescope.builtin')
local routes={}
local config={}
local function route(name,file,key)
  assert(not routes[name],name)
  assert(type(builtin[name])=='function',name)
  routes[name]={file='telescope.builtin.__'..file,key=key or name,invoke=builtin[name]}
  config[name]={prompt_title='configured '..name}
end
-- Get the field names from the exact pinned implementation rather than a
-- second native registry. Only this test reads the reference file as text.
for _,line in ipairs(vim.fn.readfile(env.UPSTREAM_DIR..'/lua/telescope/builtin/init.lua')) do
  local name,file,key=line:match('^builtin%.([%w_]+) = require_on_exported_call%("telescope%.builtin%.__(%w+)"%)%.([%w_]+)')
  if name then route(name,file,key) end
end
route('fd','files','find_files')
assert(vim.tbl_count(routes)==52)
require('telescope').setup{pickers=config}

-- The raw source bypasses defaults, unlike a public call. Stop before UI
-- creation here; the entries UI tests exercise these same calls for real.
local pickers=require('telescope.pickers')
local raw=require('telescope.builtin.__internal')
assert(raw.quickfix~=builtin.quickfix)
local captured
local original=pickers.new
pickers.new=function(opts)
  captured=opts
  return {find=function() end}
end
vim.fn.setqflist({{bufnr=api.nvim_get_current_buf(),lnum=1,col=1,text='item'}})
raw.quickfix({})
assert(not captured.prompt_title and not captured.bufnr and not captured.winnr)
assert(select('#',builtin.quickfix({}))==0)
assert(captured.prompt_title=='configured quickfix' and captured.bufnr and captured.winnr)
pickers.new=original

local count=0
for name,route in pairs(routes) do
  local mod=require(route.file)
  local original=mod[route.key]
  assert(type(original)=='function' and original~=route.invoke,name)
  local calls=0
  local token=function() end
  mod[route.key]=function(opts,...)
    assert(select('#',...)==0 and opts.token==token,name)
    assert(opts.prompt_title=='configured '..name,name)
    assert(opts.bufnr==api.nvim_get_current_buf() and opts.winnr==api.nvim_get_current_win(),name)
    calls=calls+1
    return nil,'not an adapter error'
  end
  assert(select('#',route.invoke{token=token})==0 and calls==1,name)
  mod[route.key]=original
  count=count+1
end
local file='telescope.builtin.__files'
local original=package.loaded[file]
local sentinel={}
for _=1,100 do
  package.loaded[file]=setmetatable({},{__index=function() error(sentinel) end})
  local ok,err=pcall(builtin.find_files,{})
  assert(not ok and rawequal(err,sentinel))
  package.loaded[file]={find_files=function() error(sentinel) end}
  ok,err=pcall(builtin.fd,{})
  assert(not ok and rawequal(err,sentinel))
end
package.loaded[file]=original
if not reference then
  for key in pairs(package.loaded) do assert(not key:match('^plenary%.'),'unexpected dependency: '..key) end
  print(('PASS dispatch: %d public routes, raw defaults, 200 protected lookup and callback errors'):format(count))
end
