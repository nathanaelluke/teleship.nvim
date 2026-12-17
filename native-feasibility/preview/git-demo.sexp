; Test-only export. Runtime calls are registered via native_git_install.
(add
  (fn ship_cb_git_source_test ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let _ (LuaApi.Raw.lua_checkstack s (LuaApi.c 80)))
      (match (GitSource.load s (LuaApi.text s 1) 2)
        ((tuple opts rows) 2)
        ((error (:preview reason)) (PV.failure s reason)))))
  (fn luaopen_telescope_native_git_test ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table s 0 10)
      (LuaApi.bind s "source" "ship_cb_git_source_test")
      (native_git_install s (LuaApi.top s))
      1))
  (fn git_test_roots ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let _ (em_retain 0))
      (let _ (ship_cb_safe_index 0))
      (let _ (ship_cb_git_source_test s))
      (let _ (luaopen_telescope_native_git_test s))
      (let _ (native_git_roots s))
      0)))
