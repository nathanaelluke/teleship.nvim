(add
  (fn (program) native_sorters ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (do
        (let l (LuaApi.null))
        (let lookup (ship_cb_safe_index 0))
        (let open_modules (+ (luaopen_telescope_sorters l) (luaopen_telescope_algos_string_distance l)))
        (let fzy (+ (luaopen_telescope_algos_fzy l) (ship_cb_fzy l)))
        (let dispatch (+ (ship_cb_sorter 0) (ship_cb_sorter_inner 0)))
        (Std.Exit.Failure (+ (+ lookup open_modules) (+ fzy dispatch))))
      Std.Exit.Success)))
