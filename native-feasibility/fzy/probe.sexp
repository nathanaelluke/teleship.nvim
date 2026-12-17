(add
  (module (foreign "C") Lua
    (fn push_integer ((state Int) (value Int)) (returns Unit) (effects) (errors) (foreign "lua_pushinteger")))
  (fn luaopen_telescope ((state Int)) (returns Int)
    (do (Lua.push_integer state 42) 1))
  (fn (program) probe ((args (Std.Array String))) (returns Std.Exit)
    (if (== (luaopen_telescope 1) 1) Std.Exit.Success (Std.Exit.Failure 1))))
