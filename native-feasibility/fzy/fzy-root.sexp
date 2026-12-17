(add
  (fn (program) fzy_native ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (Std.Exit.Failure (+ (luaopen_telescope_algos_fzy (LuaApi.null)) (ship_cb_fzy (LuaApi.null))))
      Std.Exit.Success)))
