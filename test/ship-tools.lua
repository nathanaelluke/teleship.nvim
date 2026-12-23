-- Ship's own sgrep and sfd are used whenever they are installed.
if vim.fn.executable("sgrep")==0 or vim.fn.executable("sfd")==0 then
  print("SKIP: sgrep and sfd are not installed")
  return
end
local open_active=dofile(vim.fs.dirname(debug.getinfo(1,"S").source:sub(2)).."/helper.lua")
local b=require("telescope.builtin")
local root=vim.fn.tempname()
vim.fn.mkdir(root.."/sub","p")
vim.fn.mkdir(root.."/.git","p")
vim.fn.writefile({"alpha (one)","","  ","beta"},root.."/a.txt")
vim.fn.writefile({"alpha two"},root.."/sub/b c.lua")
vim.fn.writefile({"alpha hidden"},root.."/.hidden")
vim.fn.writefile({"alpha ignored"},root.."/skip.log")
vim.fn.writefile({"*.log"},root.."/.gitignore")
vim.uv.fs_symlink(root.."/a.txt",root.."/link")
-- Record the commands the pickers start.
local spawn,ran=vim.uv.spawn,{}
vim.uv.spawn=function(cmd,...) ran[#ran+1]=vim.fs.basename(cmd) return spawn(cmd,...) end
local function expect(tool,name,opts,want)
  ran={}
  opts=vim.tbl_extend("force",{cwd=root,previewer=false,initial_mode="normal"},opts)
  local s=open_active(b[name],opts)
  local rows
  local ok=vim.wait(8000,function()
    rows={}
    if not s.manager then return false end
    for e in s.manager:iter() do rows[#rows+1]=e.value end
    table.sort(rows)
    return vim.deep_equal(rows,want)
  end,5)
  assert(ok,name..": "..vim.inspect(rows))
  assert(vim.tbl_contains(ran,tool),tool.." expected, ran "..vim.inspect(ran))
  for _,other in ipairs({"rg","fd","fdfind","find"}) do assert(not vim.tbl_contains(ran,other),other) end
  require("telescope.actions").close(s.prompt_bufnr)
end
assert(require("telescope.config").values.vimgrep_arguments[1]=="sgrep")
expect("sgrep","find_files",{},{"a.txt","sub/b c.lua"})
expect("sgrep","find_files",{no_ignore_parent=true},{"a.txt","sub/b c.lua"})
expect("sgrep","find_files",{no_ignore=true},{"a.txt","skip.log","sub/b c.lua"})
expect("sgrep","find_files",{hidden=true},{".gitignore",".hidden","a.txt","sub/b c.lua"})
expect("sgrep","find_files",{search_file="b c"},{"sub/b c.lua"})
expect("sgrep","find_files",{search_dirs={"sub"}},{"sub/b c.lua"})
expect("sfd","find_files",{follow=true},{"a.txt","link","sub/b c.lua"})
expect("sfd","find_files",{follow=true,no_ignore_parent=true},{"a.txt","link","sub/b c.lua"})
expect("sfd","find_files",{follow=true,search_dirs={"sub"}},{"sub/b c.lua"})
expect("sfd","find_files",{find_command={"sfd","--type","f"},no_ignore_parent=true},{"a.txt","sub/b c.lua"})
expect("sgrep","grep_string",{search="alpha ("},{"a.txt:1:1:alpha (one)"})
expect("sgrep","grep_string",{search=""},{"a.txt:1:1:alpha (one)","a.txt:4:1:beta","sub/b c.lua:1:1:alpha two"})
expect("sgrep","grep_string",{search="alph?a t",use_regex=true},{"sub/b c.lua:1:1:alpha two"})
expect("sgrep","live_grep",{default_text="alpha",glob_pattern="*.lua"},{"sub/b c.lua:1:1:alpha two"})
expect("sgrep","live_grep",{default_text="alpha",search_dirs={"sub"}},{"sub/b c.lua:1:1:alpha two"})
vim.uv.spawn=spawn
vim.fn.delete(root,"rf")
print("PASS: sgrep and sfd list files and search text without ripgrep or fd")
