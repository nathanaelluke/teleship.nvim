local function active(...)
  assert(select("#", ...) == 0, "public builtin returned a value")
  return assert(require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf()))
end
local a, conf, state=vim.api,require("telescope.config").values,require"telescope.state"
local pickers,finders,builtin=require"telescope.pickers",require"telescope.finders",require"telescope.builtin"
local origin=a.nvim_get_current_win()
local resets, factories=0,0
conf.history={handler=function()
  factories=factories+1
  return {reset=function()resets=resets+1 end}
end}
state.set_global_key("history",nil)
local function opts(t)
  return vim.tbl_extend("force",{
    finder=finders.new_table{results={"first","second"}},
    previewer=false,initial_mode="normal",cache_picker=true},t)
end
local windows=0
local p=pickers.new(opts{get_window_options=function(owner,cols,rows)
  assert(owner.finder and cols>20 and rows>10)
  windows=windows+1
  return {prompt={height=1,width=19,line=2,col=3,border=true},
          results={height=4,width=19,line=5,col=3,border=true}}
end})
assert(select("#", p:find()) == 0, "picker:find returned a value")
assert(p.stats.displayed==2 and a.nvim_win_get_width(p.prompt_win)==19)
p:close()
assert(resets==1 and factories==1)
local q=active(builtin.resume{initial_mode="normal"})
assert(q~=p and windows==2 and a.nvim_win_get_width(q.prompt_win)==19)
q:close()
assert(resets==2 and factories==1)
local r=active(builtin.resume{initial_mode="normal",layout_strategy="center"})
assert(windows==2 and r.layout_strategy=="center")
r:close()
assert(resets==3 and factories==1)
local mounted,updated,removed={},{},{}
local factory=function(owner)
  local function open(line,height,enter)
    local buf=a.nvim_create_buf(false,true)
    vim.bo[buf].bufhidden="wipe"
    local win=a.nvim_open_win(buf,enter,{relative="editor",row=line,col=2,width=28,height=height,style="minimal"})
    return {bufnr=buf,winid=win}
  end
  return setmetatable({owner=owner},{__index={
    mount=function(self)
      mounted[#mounted+1]=self.owner
      self.results=open(5,4,false)
      self.prompt=open(3,1,true)
    end,
    update=function(self)
      updated[#updated+1]=self.owner
      a.nvim_win_set_width(self.results.winid,31)
    end,
    unmount=function(self)
      removed[#removed+1]=self.owner
      for _,pane in ipairs({self.prompt,self.results})do a.nvim_win_close(pane.winid,true)end
    end,
  }})
end
local x=pickers.new(opts{create_layout=factory})
assert(select("#", x:find()) == 0, "picker:find returned a value")
assert(x.layout.owner==x and mounted[1]==x and x:get_selection().value=="first")
x:set_selection(x:get_row(2))
x:full_layout_update()
assert(updated[1]==x and a.nvim_win_get_width(x.results_win)==31 and x:get_selection().value=="second")
x:close()
assert(#removed==1 and removed[1]==x and a.nvim_get_current_win()==origin)
local y=active(builtin.resume{initial_mode="normal"})
assert(mounted[2]==y and y:get_selection().value=="second")
y:close()
assert(removed[2]==y and #removed==2 and #a.nvim_list_wins()==1)
for _,key in ipairs({"get_window_options","create_layout","winblend","mount","layout_config"}) do
  local marker={key}
  local function fail()error(marker,0)end
  local extra={[key]=fail}
  if key=="mount" then
    extra={create_layout=function()return{mount=fail,unmount=function()end}end}
  elseif key=="layout_config" then extra={layout_config={width=fail}} end
  local ok,msg=pcall(function()pickers.new(opts(extra)):find()end)
  assert(not ok and msg==marker,key..": "..vim.inspect(msg))
  assert(#a.nvim_list_wins()==1 and #state.get_existing_prompt_bufnrs()==0)
end
print("PASS: custom geometry and layout replay, history initialization/reset, metatable methods and five layout errors")
