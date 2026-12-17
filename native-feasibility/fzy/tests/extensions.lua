-- Test-only external dependencies: unmodified fzf-native, file-browser and ui-select.
local a=vim.api
vim.o.lines,vim.o.columns=54,168
local root=vim.fn.tempname().." spaced"
vim.fn.mkdir(root,"p")
local path=root.."/needle.lua"
vim.fn.writefile({"-- heading","local answer=42"},path)
vim.fn.writefile({"-- heading","local other=1"},root.."/other.lua")
vim.fn.writefile({"needle\tneedle.lua\t2","other\tother.lua\t2"},root.."/tags")
local t=require("telescope")
local s=require("telescope.actions.state")
local conf=require("telescope.config")
local origin=a.nvim_get_current_win()
local function pane()
  local picker
  assert(vim.wait(4500,function()
    picker=s.get_current_picker(a.nvim_get_current_buf())
    return picker and not picker.closed and picker:get_selection()~=nil
  end,4),"no current picker")
  return picker
end
local function enter()
  a.nvim_feedkeys(vim.keycode("<CR>"),"x",false)
end
local function run()
  t.setup({defaults={initial_mode="normal"}, extensions={
    file_browser={cwd=root,path=root,use_fd=false,git_status=false,initial_mode="normal",previewer=false,default_text="needle"},
    fzf={case_mode="ignore_case",fuzzy=true},
    ["ui-select"]={require("telescope.themes").get_dropdown({initial_mode="normal"})}
  }})
  local stock=conf.values.generic_sorter
  local fzf=t.load_extension("fzf")
  local browser=t.extensions.file_browser
  local choose=t.load_extension("ui-select")
  assert(t.load_extension("file_browser")==browser and t.load_extension("fzf")==fzf and t.extensions["ui-select"]==choose)
  assert(conf.values.generic_sorter~=stock and require("telescope._extensions")._health.fzf)
  assert(vim.tbl_contains(vim.fn.getcompletion("Telescope file_browser file_br","cmdline"),"file_browser"))
  vim.cmd([[Telescope builtin previewer=false include_extensions=true use_default_opts=true default_text="file_browser : file_browser"]])
  local gallery=pane()
  local item=gallery:get_selection()
  assert(item.text=="file_browser : file_browser" and item.callback==browser.file_browser)
  assert(item.filename:find("file_browser.lua",1,true))
  for _,entry in ipairs(gallery.entries) do
    assert(not entry.text:match("file_browser : _"))
  end
  enter()
  assert(gallery.closed)
  local fb=pane()
  assert(fb:get_selection().value:find("needle.lua",1,true))
  enter()
  assert(vim.wait(3000,function() return a.nvim_buf_get_name(0)==path end,3))
  vim.cmd('Telescope tags previewer=false ctags_file="'..root..'/tags" default_text="nee !other"')
  local tags=pane()
  assert(tags:get_selection().tag=="needle" and tags.manager:num_results()==1)
  enter()
  assert(tags.closed and a.nvim_win_get_cursor(0)[1]==2 and a.nvim_buf_get_name(0)==path)
  local choice,position
  vim.ui.select({"not first","needle"},{prompt="Choose:"},function(item,index) choice,position=item,index end)
  local picker=pane()
  picker:set_prompt("needle !first")
  assert(vim.wait(3000,function() return picker:get_selection() and picker:get_selection().value.idx==2 end,3))
  enter()
  assert(vim.wait(3000,function() return choice=="needle" and position==2 end,3))
  assert(a.nvim_get_current_win()==origin and #a.nvim_list_wins()==1)
end
local ok,err=xpcall(run,debug.traceback)
vim.fn.delete(root,"rf")
assert(ok,err)
print("PASS: simultaneous extension setup, gallery→file-browser, fzf-native tag filtering, real ui-select with retained choice")
