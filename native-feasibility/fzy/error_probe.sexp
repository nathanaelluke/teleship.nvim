(add
  (module (foreign "C") ErrorInvoke
    (fn invoke ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_test_inner")))
  (fn ship_cb_test_inner ((raw Int)) (returns Int)
    (do
      (let l (LuaApi.pointer (Std.Bits.of_int raw)))
      (let msg (++ "rejected:" (LuaApi.text l 1)))
      (LuaApi.push l msg)
      -1))
  (fn ship_cb_error ((raw Int)) (returns Int)
    (LuaApi.finish raw (ErrorInvoke.invoke raw)))
  (fn luaopen_telescope_error ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do (LuaApi.table l 0 1)
        (LuaApi.bind l "fail" "ship_cb_error")
        1))
  (fn (program) error_probe ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (Std.Exit.Failure (+ (luaopen_telescope_error (LuaApi.null)) (+ (ship_cb_error 0) (ship_cb_test_inner 0))))
      Std.Exit.Success)))
