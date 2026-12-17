(add
  (fn (program) native_command ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (do
        (let l (LuaApi.null))
        (let lookup (ship_cb_safe_index 0))
        (let events (+ (+ (luaopen_telescope_operators l) (luaopen_telescope_debounce l)) (+ (ship_cb_events 0) (ship_cb_events_inner 0))))
        (let loaders (+ (luaopen_telescope_command l) (luaopen_telescope__extensions l)))
        (let dispatch (+ (ship_cb_command 0) (ship_cb_command_inner 0)))
        (Std.Exit.Failure (+ (+ lookup events) (+ loaders dispatch))))
      Std.Exit.Success)))
