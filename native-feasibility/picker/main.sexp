(add
  (fn (program) picker_probe ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 0)
      (Std.Exit.Failure (+ (native_picker_roots) (ship_cb_safe_index 0)))
      Std.Exit.Success)))
