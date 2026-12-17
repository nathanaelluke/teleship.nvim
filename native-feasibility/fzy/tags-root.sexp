(add
  (fn luaopen_test_tags ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table l 0 5)
      (match (NativeTags.install l (LuaApi.top l)) ((error :callback) 0) (_ 1))))
  (fn (program) native_tags ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (do
        (let l (LuaApi.null))
        (let lookup (ship_cb_safe_index 0))
        (let loaders (+ (luaopen_test_tags l) (native_tag_roots)))
        (Std.Exit.Failure (+ lookup loaders)))
      Std.Exit.Success)))
