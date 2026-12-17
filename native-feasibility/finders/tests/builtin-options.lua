-- Configure the exact same picker defaults and attachment hooks against
-- pinned builtin/init.lua and our native wrapper. No editor UI needed.
local source=assert(vim.env.UPSTREAM_DIR).."/lua/telescope/builtin/init.lua"
local base=assert(vim.env.SHIP_FINDER_NATIVE).."/lua/telescope/"
local native=assert(package.loadlib(base.."_builtin_options.so","luaopen_telescope__builtin_options"))()
local cfg=require("telescope.config")
local reference=assert(loadfile(source))()
local output, log
local original=function(opts, ...)
  assert(select("#",...)==0,"extra options reached implementation")
  output=opts
  if opts.attach_mappings then
    local value=opts.attach_mappings(33,function(mode,key,target)
      log[#log+1]={"map",mode,key,target}
    end)
    log[#log+1]={"return",value}
  end
  return opts,42,nil,...
end
package.loaded["telescope.builtin.__lsp"]={references=original}
local host={lsp_references=original,constant=77}
assert(native.wrap(host)==host and host.constant==77 and debug.getinfo(host.lsp_references).what=="C")
local first=host.lsp_references
assert(native.wrap(host)==host and first==host.lsp_references)
local map_target=function() end
local function trace(fn,mask,theme)
  log={}
  local function yes(i) return bit.band(mask,i)~=0 end
  local defaults={show_line=true, prompt_title="per-picker", layout_config={ height=.6 },
                  theme=theme or nil, nested={v=2}, file_ignore_patterns={"tmp"}}
  if yes(1) then defaults.mappings={n={x=map_target},i={f=false}} end
  if yes(2) then defaults.attach_mappings=function(buf) log[#log+1]={"configured",buf}; return true end end
  cfg.pickers.lsp_references=defaults
  local opts={marker=map_target}
  if yes(4) then opts.attach_mappings=function(buf) log[#log+1]={"call",buf}; return false end end
  if yes(8) then opts.show_line=false; opts.prompt_title="direct"; opts.nested={v=5} end
  if yes(16) then opts.bufnr=103; opts.winnr=325 end
  if yes(32) then opts.layout_config={width=.77} end
  if yes(64) then opts.file_ignore_patterns={} end
  assert(select("#",fn(opts,"tail"))==0,"public builtin returned internal values")
  assert(output.marker==map_target)
  assert(output.bufnr==(yes(16) and 103 or vim.api.nvim_get_current_buf()))
  assert(output.winnr==(yes(16) and 325 or vim.api.nvim_get_current_win()))
  assert(not yes(8) or output.nested==opts.nested)
  if type(output.layout_config.width)=="function" then local width=output.layout_config.width; output.layout_config.width={width(nil,40,20),width(nil,160,80)} end
  output.attach_mappings=nil
  return {opts=output, log=log,from_config=output.nested==defaults.nested}
end
local total=0
for _,theme in ipairs({false,"cursor","dropdown","ivy"}) do
  for mask=0,127 do
    local want=trace(reference.lsp_references,mask,theme)
    local got=trace(host.lsp_references,mask,theme)
    assert(vim.deep_equal(want,got),vim.inspect({theme,mask,want,got}))
    total=total+1
  end
end
local raw={};local failure={}
raw.foo=function() error(failure) end
raw.bar=function() return nil,failure end
native.wrap(raw)
for i=1,1000 do
  local ok,err=pcall(raw.foo)
  assert(not ok and err==failure)
  ok,err=pcall(raw.bar)
  assert(not ok and err==failure)
  ok,err=pcall(native.apply,"foo",setmetatable({},{__newindex=function() error(failure) end}))
  assert(not ok and err==failure)
end
print(("PASS: native apply_config, %d exact upstream picker/theme/attachment cases, zero results, exceptions, idempotence"):format(total))
