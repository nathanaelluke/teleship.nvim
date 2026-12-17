local function active(...)
  assert(select("#", ...) == 0, "public builtin returned a value")
  return assert(require("telescope.actions.state").get_current_picker(vim.api.nvim_get_current_buf()))
end
-- Reopen native and extension pickers without serializing callback objects.
local api = vim.api
local state = require "telescope.state"
local action_state = require "telescope.actions.state"
local actions = require "telescope.actions"
local pickers = require "telescope.pickers"
local finders = require "telescope.finders"
local builtin = require "telescope.builtin"
local resume = assert(builtin.resume)
local gallery = assert(builtin.pickers)
local function list() return state.get_global_key("cached_pickers") or {} end
local errors, resumes = {}, {}
local notify = vim.notify
vim.notify = function(msg) errors[#errors+1]=msg end
api.nvim_create_autocmd("User", {pattern="TelescopeResumePost", callback=function()
  resumes[#resumes+1] = api.nvim_get_current_buf()
end})
assert(not resume() and not gallery() and #errors==2)
local calls, callbacks = 0, 0
local finder = finders.new_dynamic({fn=function(query)
  calls = calls + 1
  return { query.."1", query.."2", query.."3", query.."4" }
end})
local p = pickers.new({
  finder = finder, initial_mode="normal", prompt_title="Cache test", sorting_strategy="ascending",
  default_text="x", cache_picker={num_pickers=3,limit_entries=3},
  on_complete={function() callbacks = callbacks + 1 end},
})
assert(select("#", p:find()) == 0, "picker:find returned a value")
assert(calls == 1 and callbacks == 1 and #list() == 0)
p:set_selection(1)
p:toggle_selection()
local first=p:get_selection()
assert(first.value=="x2")
p:close()
assert(not p.cache_error,p.cache_error)
assert(#list()==1 and list()[1]==p and p.cache_picker.is_cached)
assert(p.manager:num_results()==3)
local again = active(resume())
assert(again:get_selection()==first and again:get_multi_selection()[1]==first)
assert(again.manager:num_results()==3 and calls==1 and callbacks==1)
assert(#resumes==1 and resumes[1]==again.prompt_bufnr)
again:close()
assert(#list()==1 and list()[1]==again and not again.cache_error)
local changed = active(resume({default_text="z",cache_picker=false}))
assert(changed:get_selection().value=="z1" and changed:_get_prompt()=="z")
assert(calls==2 and callbacks==2 and #resumes==2)
changed:close()
assert(#list()==0)
local function make(title,q,options)
  local row={value=title,display=title,ordinal=title}
  local picker=pickers.new({
    entries={row},initial_mode="normal",prompt_title=title,default_text=q,
    cache_picker=options or {num_pickers=3},previewer=false,
  })
  assert(select("#", picker:find()) == 0, "picker:find returned a value")
  picker:close()
  return picker
end
make("Ignored","",{ignore_empty_prompt=true})
assert(#list()==0)
make("One","1"); make("Two","2"); make("Three","3"); make("Four","4")
assert(#list()==3 and list()[1].prompt_title=="Four" and list()[3].prompt_title=="Two")
assert(not resume({cache_index=4}) and errors[#errors]:find("Index too large"))
local older = active(resume({cache_index=3,initial_mode="normal"}))
assert(older.prompt_title=="Two" and older:_get_prompt()=="2")
older:close()
assert(#list()==3 and list()[1]==older and list()[2].prompt_title=="Four")
make("Ignored","",{ignore_empty_prompt=true,num_pickers=2})
assert(#list()==2 and list()[1]==older)
local g = active(gallery({initial_mode="normal",sorting_strategy="ascending",previewer=false}))
assert(g and g:get_selection().value==older)
actions.remove_selected_picker(g.prompt_bufnr)
assert(#list()==1 and g:get_selection().value==list()[1])
actions.select_default(g.prompt_bufnr)
local selected = assert(action_state.get_current_picker(api.nvim_get_current_buf()))
assert(selected.prompt_title=="Four" and selected:_get_prompt()=="4")
selected:close()
assert(#list()==1)
local last=active(gallery({initial_mode="normal",previewer=false}))
actions.remove_selected_picker(last.prompt_bufnr)
assert(last.closed and #list()==0)
local done,emit
local starts=0
local async=setmetatable({close=function()end},{__call=function(_,q,output,finish)
  starts=starts+1; emit=output;done=finish
end})
local waiting=pickers.new({finder=async,initial_mode="normal"})
assert(select("#", waiting:find()) == 0, "picker:find returned a value")
local last_emit, last_done=emit,done
last_emit({display="partial",ordinal="partial",value="partial"})
waiting:close()
local replay = active(resume())
assert(starts==2,"a partial query must not become a completed cache entry")
assert(last_emit({display="stale",ordinal="stale",value="stale"})==true)
last_done()
emit({display="latest",ordinal="latest",value="latest"})
done()
assert(replay:get_selection().value=="latest" and replay.manager:num_results()==1)
replay:close()
vim.notify=notify
assert(#api.nvim_list_wins()==1 and #state.get_existing_prompt_bufnrs()==0)
print("PASS: native cache identity, limits, indexed replay, gallery, deletion, stale callbacks")
