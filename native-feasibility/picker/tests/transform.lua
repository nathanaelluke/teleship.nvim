local original = assert(loadfile(vim.env.UPSTREAM_DIR .. "/lua/telescope/actions/mt.lua"))()
local mt = require("telescope.actions.mt")
local function same(a, b, why)
  assert(vim.deep_equal(a, b), (why or "mismatch") .. ": " .. vim.inspect({ expected = a, actual = b }))
end
local function exercise(module)
  local trace = {}
  local function record(label)
    return function(value) trace[#trace + 1] = { label, value } end
  end
  local a = module.transform_mod(setmetatable({
    left = { pre = record("static pre"), post = record("static post"),
      action = function(v) record("default")(v); return v, v + 1, nil, "ignored" end },
    right = function(v) record("right")(v); return "right", v * 2 end,
    empty = function() return nil end,
  }, { __index = function(_, name) return "unknown " .. name end }))
  local b = module.transform_mod({
    third = function(x) return x ^ 2 end, left = function(x) return "other", x end,
  })
  local combined = a.left + a.empty + b.third + a.right
  a.left:enhance({ pre = record("before"), post = record("after") })
  a.right:enhance({ post = record("after right") })
  trace[#trace + 1] = { combined(3) }
  a.left:replace_if(function(x) record("lower")(x); return x <= 0 end,
    function(n) record("replaced")(n); return false, "negative" end)
  a.left:replace_map({ [function(x) record("higher")(x); return x == 0 end] = function() return "zero" end })
  for _, x in ipairs({ 5, 0, -3 }) do
    local result = { combined(x) }
    trace[#trace + 1] = result
    trace[#trace + 1] = { b.left(x) }
  end
  trace[#trace + 1] = a.missing
  assert(not pcall(combined.replace, combined, function() end))
  assert(not pcall(combined.enhance, combined, {}))
  a._clear()
  trace[#trace + 1] = { a.left(6) }
  module.clear_all()
  trace[#trace + 1] = { combined(6) }
  local dynamic = module.transform_mod({ inner = function() return "old" end })
  dynamic.inner:enhance({ pre = function()
    dynamic.inner:replace(function() return "new" end)
  end })
  trace[#trace + 1] = dynamic.inner()
  module.clear_all()
  return trace
end
same(exercise(original), exercise(mt), "action metatables")
local err, value = {}, {}
local a = mt.transform_mod {
  unpack_test = function(...) return ... end,
  throw = function() error(err) end,
}
local args = {}
for i=1,100 do args[i] = value end
for i=1,250 do
  local ok, message = pcall(a.throw)
  assert(not ok and message == err)
  local out = { (a.unpack_test + a.unpack_test)(unpack(args)) }
  assert(#out == 200 and out[200] == value)
end
local weak = setmetatable({}, {__mode="v"})
local function temporary()
  local t=mt.transform_mod({foo=function() return 1 end})
  weak[1]=t.foo
  weak[2]=getmetatable(t.foo)
end
temporary()
collectgarbage(); collectgarbage()
assert(not next(weak))
print("PASS: native action transforms, replacement precedence, errors, collection and multiple returns")
