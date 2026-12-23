-- Results go through a fast path when a sorter's own `score` method is in
-- place. Replacing that method with a wrapper that calls it forces the plain
-- one-entry-at-a-time path, so both must give the same picker.
local sorters=require("telescope.sorters")
local pickers=require("telescope.pickers")
local finders=require("telescope.finders")
local actions=require("telescope.actions")
math.randomseed(7)
local words={"src","Mod","test","item","bar_baz","main","README","é","a b"}
local lines={}
for i=1,2500 do
  local out={}
  for j=1,math.random(4) do out[j]=words[math.random(#words)]..(math.random()<.3 and i or "") end
  lines[i]=table.concat(out,"/")
end
local lazy={__index=function(t,k) return rawget(t,({value=1,ordinal=1,display=1})[k]) end}
local makers={
  plain=function(l) return {value=l,ordinal=l,display=l,kind="k"..#l%3} end,
  lazy=function(l) return setmetatable({l,kind="k"..#l%3},lazy) end,
  partial=function(l)
    if #l%5==0 then return nil end
    return {value=l,display=l,kind="k"..#l%3,ordinal=#l%7~=0 and l or nil,valid=#l%4~=0}
  end,
}
local function find(p,l) return l:find(p,1,true) end
local cases={
  fzy=sorters.get_fzy_sorter,
  ngram=sorters.get_generic_fuzzy_sorter,
  file=sorters.get_fuzzy_file,
  substring=sorters.get_substr_matcher,
  index=sorters.fuzzy_with_index_bias,
  tags=function() return sorters.prefilter({tag="kind",sorter=sorters.get_fzy_sorter()}) end,
  lua=function()
    return sorters.new({discard=true,scoring_function=function(_,p,l) return find(p,l) and 1/(#l+1) or -1 end})
  end,
  empty_score=function()
    return sorters.new({scoring_function=function(_,_,l) if #l%2==0 then return false end end})
  end,
  adds=function()
    return sorters.new({scoring_function=function(_,_,l,entry,add) if #l%9==0 then add(.5,entry) end return 2 end})
  end,
  swaps=function()
    local n=0
    return sorters.new({scoring_function=function(self)
      n=n+1
      if n%700==0 then self.scoring_function=function(_,_,l) return #l end end
      return 5
    end})
  end,
  filter=function()
    return sorters.new({
      filter_function=function(_,p,entry) return #entry.value%4==0 and -1 or 0,p:sub(1,3) end,
      scoring_function=function(_,p,l) return find(p,l) and #l or -1 end,
    })
  end,
}
local function run(maker,make,ignore,plain)
  local sorter=make({})
  if plain then
    local score=sorter.score
    sorter.score=function(...) return score(...) end
  end
  local picker=pickers.new({previewer=false,file_ignore_patterns=ignore},{
    finder=finders.new_table({results=lines,entry_maker=maker}),sorter=sorter})
  local done=false
  picker:register_completion_callback(function() done=true end)
  picker:find()
  local out={}
  for _,prompt in ipairs({"","mo","mod1","src","k1:mo","zzzz"}) do
    if prompt~="" then done=false picker:set_prompt(prompt) end
    assert(vim.wait(20000,function() return done and picker:_get_prompt()==prompt end,1),"no results for "..prompt)
    local manager,stats=picker.manager,picker.stats
    out[#out+1]=("%s: %d kept, %d processed, %d filtered"):format(prompt,manager:num_results(),stats.processed,stats.filtered)
    for i=1,math.min(manager:num_results(),300) do
      local entry=manager:get_entry(i)
      out[#out+1]=("%s %s %.14g"):format(entry.index,entry.value,manager:get_score(i))
    end
  end
  out[#out+1]=table.concat(vim.fn.sort(vim.tbl_keys(sorter.tags or {})),",")
  actions.close(picker.prompt_bufnr)
  return out
end
local total=0
for name,make in pairs(cases) do
  for kind,maker in pairs(makers) do
    for _,ignore in ipairs({{},{"^src","README$"}}) do
      local fast,slow=run(maker,make,ignore,false),run(maker,make,ignore,true)
      assert(#fast==#slow,("%s with %s entries: %d lines, not %d"):format(name,kind,#fast,#slow))
      for i=1,#fast do
        assert(fast[i]==slow[i],("%s with %s entries: %q, not %q"):format(name,kind,fast[i],slow[i]))
      end
      total=total+1
    end
  end
end
print(("PASS: %d combinations of sorter, entry and ignore pattern rank the same in pages and one by one"):format(total))
