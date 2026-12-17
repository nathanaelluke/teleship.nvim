
-- Test-only: Harbor benign callback errors as original Lua values at
-- public previewer entry points, not string approximations.
local a, E = vim.api, vim.env
local stock = E.PREVIEW_CALLBACK_STOCK ~= nil
if stock then
  vim.opt.rtp:prepend(assert(E.PLENARY_DIR))
  vim.opt.rtp:prepend(assert(E.UPSTREAM_DIR))
elseif E.R then
  vim.opt.rtp:prepend(E.R)
end
local P = require("telescope.previewers")
if not stock then assert(debug.getinfo(P.new, "S").what == "C") end
local outcomes, serial = {}, 0
local function run(label, token, fn)
  serial = serial + 1
  local old = {}
  for _, b in ipairs(a.nvim_list_bufs()) do old[b] = true end
  local empty = a.nvim_create_buf(false, true)
  local win = a.nvim_open_win(empty, false, {
    relative = "editor", row = 1, col = 1, width = 24, height = 8, style = "minimal",
  })
  local entry = { value = "example", filename = a.nvim_get_runtime_file("doc/help.txt", false)[1] }
  local status = { layout = { preview = { winid = win, bufnr = empty } } }
  local fail = function() error(token, 0) end
  local ok, caught = pcall(fn, fail, entry, status)
  if ok or caught ~= token then
    outcomes[#outcomes+1] = ("%s: throws %s with identity, got ok=%s, %s")
      :format(label, type(token), tostring(ok), tostring(caught))
  end
  vim.wait(8, function() return false end, 3)
  if a.nvim_win_is_valid(win) then a.nvim_win_close(win, true) end
  for _, b in ipairs(a.nvim_list_bufs()) do
    if not old[b] and a.nvim_buf_is_valid(b) then a.nvim_buf_delete(b, { force = true }) end
  end
end
local tests = {
  ["generic ctor lookup"] = function(f) P.new(setmetatable({}, { __index = f })) end,
  ["buffer ctor lookup"] = function(f)
    P.new_buffer_previewer(setmetatable({}, { __index = f }))
  end,
  ["buffer ctor write"] = function(f)
    P.new_buffer_previewer(setmetatable({ define_preview = function() end }, { __newindex = f }))
  end,
  ["terminal ctor lookup"] = function(f)
    P.new_termopen_previewer(setmetatable({}, { __index = f }))
  end,
  ["generic preview"] = function(f, e, s) P.new { preview_fn = f }:preview(e, s) end,
  ["generic setup"] = function(f, e, s) P.new { setup = f }:preview(e, s) end,
  ["buffer setup"] = function(f, e, s)
    P.new_buffer_previewer { setup = f, define_preview = function() end }:preview(e, s)
  end,
  ["terminal command"] = function(f, e, s)
    P.new_termopen_previewer { get_command = f }:preview(e, s)
  end,
  ["buffer define"] = function(f, e, s) P.new_buffer_previewer { define_preview = f }:preview(e, s) end,
  ["cache key"] = function(f, e, s)
    P.new_buffer_previewer { get_buffer_by_name = f, define_preview = function() end }:preview(e, s)
  end,
  ["title"] = function(f, e) P.new { title = f }:title(e) end,
  ["dynamic title"] = function(f, e) P.new { dyn_title = f }:title(e, true) end,
  ["__tostring title"] = function(f, e) P.new { title = setmetatable({}, { __tostring = f }) }:title(e) end,
  ["buffer teardown"] = function(f) P.new_buffer_previewer { teardown = f, define_preview = function() end }:teardown() end,
  ["generic teardown"] = function(f) P.new { teardown = f }:teardown() end,
  ["scroll"] = function(f) P.new { scroll_fn = f }:scroll_fn(1) end,
  ["horizontal scroll"] = function(f) P.new { scroll_horizontal_fn = f }:scroll_horizontal_fn(1) end,
  ["send input"] = function(f) P.new { send_input = f }:send_input("x") end,
}
for _, label in ipairs(vim.tbl_keys(tests)) do
  for _, token in ipairs({ {}, false, 42, "typed string error", newproxy() }) do
    run(label, token, tests[label])
  end
  run(label, nil, tests[label])
end
assert(#outcomes == 0, table.concat(outcomes, "\n"))
-- Reenter from a subsequent caller after an earlier failure; repeated
-- propagation must not retain any Ship frames or invalidate the Lua state.
local p = P.new { preview_fn = function(_, token) error(token, 0) end }
for i = 1, 1600 do
  local token = { i }
  local ok, why = pcall(p.preview, p, token, {})
  assert(not ok and rawequal(why, token))
end
print(("PASS: %d constructor and preview error observations, 1600 repeated identity checks"):format(serial))

