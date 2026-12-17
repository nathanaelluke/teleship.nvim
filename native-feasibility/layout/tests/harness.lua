-- External users of the three compiled testharness modules, not plugin code.
-- Pass UPSTREAM_DIR to also exercise the two unchanged bundled picker tests.
local api = vim.api
local fn = vim.fn
local tester = require "telescope.testharness"
local runner = require "telescope.testharness.runner"
local helper = require "telescope.testharness.helpers"
local checked, children = 0, 0
local function check(ok, message)
  assert(ok, message)
  checked = checked + 1
end
local function denied(pattern, action, ...)
  local ok, why = pcall(action, ...)
  check(not ok and tostring(why):find(pattern, 1, true), "Expected " .. pattern .. ", got " .. vim.inspect(why))
end
local function isolated(source)
  children = children + 1
  tester.run_string(source)
end
local function fails(pattern, source)
  children = children + 1
  denied(pattern, tester.run_string, source)
end
for _, module in ipairs({ tester, runner, helper }) do
  for name, value in pairs(module) do
    if type(value) == 'function' then check(debug.getinfo(value).what == 'C', name) end
  end
end
check(tester.debug == false and not runner.state.done, "initial state")
check(vim.deep_equal(runner.state, { done=false, results={}, msgs={} }), 'runner fields')
local input = {}
check(rawequal(tester.not_(input), input) and input._type == "are_not", 'not_ identity')
local ok, why = pcall(runner.picker, "find_files", "x", { post_typo={} })
check(not ok and vim.deep_equal(why, { case="post_typo", expected="<a valid key>", actual="post_typo" }),
  vim.inspect(why))
denied("requires an embedded editor", tester.bootstrap)
denied("An existing file", tester.run_file, "no_such_fixture")
runner.log("parent")
local saved = fn.getcwd()
local dir = fn.tempname()
local upstream = vim.env.UPSTREAM_DIR and fn.fnamemodify(vim.env.UPSTREAM_DIR, ":p")
fn.mkdir(dir .. "/lua/tests/pickers", "p")
fn.writefile({ "read me" }, dir .. "/README.md")
fn.writefile({ "not the README" }, dir .. "/telescope_one.md")
fn.writefile({ "not the README either" }, dir .. "/telescope_two.md")
-- A config in the caller's cwd must not be required as plugin source.
fn.writefile({ "error('loaded caller config')" }, dir .. "/init.lua")
api.nvim_set_current_dir(dir)
vim.g.telescope_test_timeout = 4000
vim.g.telescope_test_delay = 60
vim.g.local_harness_marker = 42
local before = api.nvim_get_current_buf()
local mark = dir .. "/proof"
local function suite()
  local user_test = ([=[
    assert(vim.g.local_harness_marker == nil)
    assert(vim.v.progpath and vim.api.nvim_get_chan_info(1).stream == 'stdio')
    assert(vim.o.loadplugins == false and vim.env.XDG_CONFIG_HOME ~= %q)
    assert(vim.env.XDG_CONFIG_HOME == vim.env.XDG_DATA_HOME)
    assert(vim.env.XDG_CONFIG_HOME == vim.env.XDG_STATE_HOME)
    assert(vim.env.XDG_CONFIG_HOME == vim.env.XDG_CACHE_HOME)
    assert(vim.api.nvim_get_runtime_file('lua/telescope/testharness.lua', false)[1] == nil)
    assert(vim.api.nvim_get_runtime_file('lua/telescope/init.lua', false)[1] == nil)
    assert(vim.api.nvim_get_runtime_file('lua/telescope/testharness.so', false)[1])
    assert(debug.getinfo(tester.run_string).what == 'C')
    assert(debug.getinfo(helper.make_globals).what == 'C')
    assert(debug.getinfo(runner.picker).what == 'C')
    assert(debug.getinfo(require('telescope.pickers').new).what == 'C')
    assert(rawequal(runner,require('telescope.testharness.runner')))
    assert(rawequal(GetFile,helper.get_file) and rawequal(GetPrompt,helper.get_prompt))
    assert(rawequal(GetResults,helper.get_results) and rawequal(GetBestResult,helper.get_best_result))
    assert(rawequal(GetSelection,helper.get_selection) and rawequal(GetSelectionValue,helper.get_selection_value))
    assert(vim.deep_equal(runner.state.msgs,{'Loading Test'}))
    vim.fn.writefile({tostring(vim.fn.getpid()),vim.env.XDG_CONFIG_HOME},%q)
    vim.cmd('edit README.md')
    assert(GetFile()=='README.md' and GetPrompt()=='read me')
    local callback=function() end
    runner.state.results={
      { expected={a={1,2}}, actual={a={1,2}}, _type='are' },
      { expected=false, actual=false, _type='_default' },
      { expected=callback,actual=callback },
      { expected=nil, actual=nil },
      tester.not_{ expected={a='equal'}, actual={a='different'} },
    }
    vim.defer_fn(function() runner.state.done = true end, 30)
  ]=]):format(vim.env.XDG_CONFIG_HOME or '', mark)
  isolated(user_test)
  local proof = fn.readfile(mark)
  check(tonumber(proof[1]) ~= fn.getpid(), 'fixture ran inside parent')
  check(fn.isdirectory(proof[2]) == 0, 'leaked XDG directory')
  check(vim.uv.kill(tonumber(proof[1]),0) == nil, 'completed editor still running')
  check(vim.g.local_harness_marker == 42 and api.nvim_get_current_buf()==before, 'parent state changed')
  check(vim.deep_equal(runner.state, { done=false, results={}, msgs={'parent'} }), 'leaked child state')
  check(_G.GetFile == nil and _G.tester == nil, 'child exposed aliases to parent')
  local filename = "with ' and spaces"
  fn.writefile(vim.split(user_test, '\n', {plain=true}), dir .. '/lua/tests/pickers/' .. filename .. '.lua')
  tester.run_file(filename)
  children = children + 1
  fails("Loading test:", 'local = !')
  fails("fixture emitted this error", 'error("fixture emitted this error")')
  fails("key", 'runner.picker("find_files", "", {bad_key={}})')
  fails("Test Case: post_typed // 7", [[
     runner.state.results={{expected=4,actual=3,case=7,location='post_typed'}}
     runner.state.done=true
  ]])
  fails('Expected not "equal"', [[
     runner.state.results={tester.not_{expected='equal',actual='equal',case=3,location='post_close'}}
     runner.state.done=true
  ]])
  fails("failure in a case", [[
     local f=runner.create_on_complete('', {post_typed={{false,function() error('failure in a case') end}}})
     f(); f()
  ]])
  -- The key stream traverses Neovim, the real native picker, selection,
  -- mappings, and closing of live windows. No monkeypatched editor or picker.
  for _, direction in ipairs({'ascending','descending'}) do
    isolated(([=[
      local f,p,s=require'telescope.finders',require'telescope.pickers',require'telescope.sorters'
      local picked, picker, prompt
      local query='alp'
      local cases={
        post_typed={
          {query,GetPrompt},
          {'alpha',GetSelectionValue},
          {'alpha',function() return GetSelection().value end},
          {true,function() return rawequal(helper.get_picker(),picker) end},
          {true,function() return helper.get_results_bufnr()==picker.results_bufnr end},
          {true,function()
            local rows=GetResults()
            local best=GetBestResult()
            return best==rows[picker.sorting_strategy=='ascending' and 1 or #rows] and best:match('alpha$')~=nil
          end},
        },
        post_close={
          {'alpha',function() return picked end},
          {false,function() return vim.api.nvim_buf_is_valid(prompt) end},
        },
      }
      local opts={
        previewer=false, sorting_strategy=%q, prompt_prefix='',
        finder=f.new_table({results={'omega','alpha','beta'}}),
        sorter=s.get_generic_fuzzy_sorter({}),
        on_select=function(entry) picked=entry.value end,
        on_complete={runner.create_on_complete(query,cases)},
      }
      picker=p.new(opts,{})
      picker:find()
      prompt=picker.prompt_bufnr
    ]=]):format(direction))
  end
  if upstream then
    for _, filename in ipairs({'find_files__readme','find_files__scrolling_descending_cycle'}) do
      local rel='lua/tests/pickers/'..filename..'.lua'
      assert(vim.uv.fs_copyfile(upstream..'/'..rel,dir..'/'..rel))
      tester.run_file(filename)
      children=children+1
    end
  end
  vim.g.telescope_test_timeout=280
  fails("timed out after 280 ms", "runner.log('unfinished')")
  fails("timed out after 280 ms", ([[
    vim.fn.writefile({tostring(vim.fn.getpid()),vim.env.XDG_CONFIG_HOME},%q)
    vim.uv.sleep(10000)
  ]]):format(mark))
  proof=fn.readfile(mark)
  check(vim.uv.kill(tonumber(proof[1]),0)==nil,'blocked child survived cancellation')
  check(fn.isdirectory(proof[2])==0,'cancelled XDG directory leaked')
  vim.g.telescope_test_timeout=4000
  isolated("runner.state.done=true")
  vim.wait(10)
  for _,ch in ipairs(api.nvim_list_chans()) do
    check(ch.stream~='job', "leaked embedded job "..vim.inspect(ch))
  end
  for name in pairs(api.nvim_eval('g:')) do
    check(not name:match('^_telescope_ship_report_'), 'leaked report key')
  end
end
local pass, reason=xpcall(suite,debug.traceback)
api.nvim_set_current_dir(saved)
fn.delete(dir,'rf')
if not pass then error(reason) end
print(('Native Telescope harness: %d checks, %d real embedded fixtures%s'):format(
  checked, children, upstream and ', 2 unchanged upstream picker scripts' or ''))
