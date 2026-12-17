(add
  (fn ship_cb_preview_prepare_test ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let base (LuaApi.top s))
      (let ok (NativePreview.prepare s (LuaApi.bytes s 1) (PV.num s 2)
        (~winid (PV.num s 3)) (~lnum (PV.num s 4))))
      (LuaApi.boolean s (&& ok (== base (LuaApi.top s))))
      1))
  (fn luaopen_telescope_preview ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table s 0 8)
      (NativePreview.install s)
      (LuaApi.bind s "prepare" "ship_cb_preview_prepare_test")
      1))
  (fn (program) preview_test ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (do
        (let s (LuaApi.null))
        (let _ (luaopen_telescope_preview s))
        (let _ (public_preview_callbacks s))
        (let _ (git_test_roots s))
        (let _ (ship_cb_preview_prepare_test s))
        (Std.Exit.Failure 1))
      Std.Exit.Success)))
