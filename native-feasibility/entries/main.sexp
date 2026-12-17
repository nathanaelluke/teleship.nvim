; Standalone test program only. The aggregate runtime installs these methods
; directly on the real builtin table and does not compile this test root.
(add
  (fn luaopen_telescope_builtin ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let module (em_table l 0 4))
      (em_list_install l module)
      (em_editor_install l module)
      (em_extra_install l module)
      1))
  (fn (program) entry_probe ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (Std.Exit.Failure (+ (+ (em_retain 0) (em_utils_retain 0))
                           (+ (+ (em_lists_retain 0) (+ (em_editor_retain 0) (+ (em_log_retain 0) (em_extra_retain 0)))) (luaopen_telescope_builtin (LuaApi.null)))))
      Std.Exit.Success)))
