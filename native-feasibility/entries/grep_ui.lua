-- Canonical JSON search must use the same public vimgrep entry contract as
-- extensions, without reparsing an ambiguous colon embedded in a filename.
local api, fn = vim.api, vim.fn
if vim.env.ENTRY_ICONS then vim.opt.runtimepath:prepend(vim.env.ENTRY_ICONS) end
local function active(...)
  assert(select('#',...)==0,'builtin should return zero values')
  return assert(require('telescope.actions.state').get_current_picker(api.nvim_get_current_buf()))
end
local builtin = require 'telescope.builtin'
local config = require('telescope.config').values
local dir = fn.tempname()
fn.mkdir(dir..'/src', 'p')
fn.writefile({'needle'},dir..'/README.md')
local path = 'src/mix:12:3:note.lua'
local text = 'π: term extra'
local raw = path..':2:5:'..text
fn.writefile({'line one',text},dir..'/'..path)
vim.o.columns = 120
vim.o.lines = 40
local count=0
local function open(kind,query,opts)
  local completed=false
  local args=vim.tbl_extend('force',{
    cwd=dir, initial_mode='normal',sorting_strategy='ascending',previewer=false,
    disable_devicons=true, on_complete={function()completed=true end},
  },opts or {})
  if kind=='grep_string' then args.search=query else args.default_text=query end
  local p=active(builtin[kind](args))
  assert(vim.wait(5000,function()return completed and p:get_selection()~=nil end,5),kind..' did not complete')
  local lines=vim.tbl_filter(function(s) return s~='' end,api.nvim_buf_get_lines(p.results_bufnr,0,-1,false))
  assert(#lines==1,vim.inspect(lines))
  count=count+1
  return p,p:get_selection(),lines[1]
end
for _,kind in ipairs({'live_grep','grep_string'}) do
  local p,e,label=open(kind,'term',{only_sort_text=true})
  assert(e.filename==path and e.path==dir..'/'..path and e.lnum==2 and e.col==5,vim.inspect(e))
  assert(e[1]==raw and e.value==raw and e.text==text and e.ordinal==text)
  assert(type(e.display)=='function' and e:display()==raw)
  assert(label=='> '..raw,vim.inspect(label))
  p:close()
  local custom_calls=0
  p,e,label=open(kind,'term',{show_line=false,disable_coordinates=true,
    path_display=function(opts,filename)
      assert(filename==path and opts.cwd==dir)
      custom_calls=custom_calls+1
      return 'label',{{{0,5},'Normal'}}
    end})
  assert(custom_calls>0 and label=='> label',vim.inspect(label))
  p:close()
  p,e,label=open(kind,'term',{entry_index={ordinal=function(entry,opts)
    assert(opts.cwd==dir and entry.filename==path)
    return 'custom '..entry.text,true
  end},path_display={'tail'}})
  assert(e.ordinal=='custom '..text and label=='> mix:12:3:note.lua:2:5:'..text,vim.inspect(label))
  p:close()
  local rows={}
  p,e,label=open(kind,'term',{entry_maker=function(...)
    assert(select('#',...)==1 and (...)==raw,vim.inspect({...}))
    local row={value=(...),display='projected result',ordinal='custom term',marker={}}
    rows[#rows+1]=row
    return row
  end})
  assert(#rows==1 and rawequal(rows[1],e) and label=='> projected result')
  p:close()
end

if vim.env.ENTRY_ICONS then
  local icons=require 'nvim-web-devicons'
  for _,strategy in ipairs({'ascending','descending'}) do
    for _,color in ipairs({true,false}) do
      config.color_devicons=color
      for _,disabled in ipairs({false,true}) do
        for _,kind in ipairs({'find_files','grep_string','live_grep'}) do
          local file=kind=='find_files'
          local p,e,label=open(kind,file and 'README.md' or 'needle', {
            sorting_strategy=strategy, disable_devicons=disabled,
          })
          local icon,group=icons.get_icon('README.md','md',{default=false})
          assert(icons.has_loaded() and icon and group)
          local ranges={}
          for _,mark in ipairs(api.nvim_buf_get_extmarks(p.results_bufnr,-1,0,-1,{details=true})) do
            if mark[4].hl_group==group then ranges[#ranges+1]={mark[3],mark[4].end_col} end
          end
          local expected='> '..(disabled and '' or icon..' ')..'README.md'..(file and '' or ':1:1:needle')
          assert(e.filename=='README.md' and label==expected,vim.inspect({label,expected}))
          local bounds=color and not disabled and {{2,2+#icon+(file and 1 or 0)}} or {}
          assert(vim.deep_equal(ranges,bounds),vim.inspect({kind,ranges,bounds}))
          p:close()
        end
      end
    end
  end
end
fn.delete(dir,'rf')
print(('PASS: %d real search picker runs: vimgrep display, overrides, colon paths, custom maker identity%s')
  :format(count,vim.env.ENTRY_ICONS and ', provider glyph/extmark ranges' or ''))
