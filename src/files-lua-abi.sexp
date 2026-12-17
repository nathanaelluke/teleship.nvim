; Native ABI entrypoint for the pure Ship file search. LuaJIT supplies
; the existing application ABI. This source never evaluates Lua source.
(add
  (fn nfile_number ((s Std.Foreign.C.VoidPtr) (n Int)) (returns Unit)
    (LuaApi.Raw.lua_pushinteger s n))
  (fn nfile_boolean ((s Std.Foreign.C.VoidPtr) (n Int)) (returns Unit)
    (LuaApi.boolean s (!= n 0)))
  (fn nfile_argument ((s Std.Foreign.C.VoidPtr) (index Int)) (returns (Std.Option String))
    (if (== (LuaApi.type_at s index) 4)
      (Std.Bytes.to_utf8 (LuaApi.bytes s index))
      Std.Option.None))
  (fn nfile_query ((s Std.Foreign.C.VoidPtr) (dir String) (prompt String)) (returns Int)
    (do
      (let hidden (!= (PV.bool s 3) 0))
      (match (TelescopeNativeFiles.search dir prompt (if hidden "1000" "0000") "" (Std.Array.empty) 250)
        (result
          (do
            (let body (Std.Array.at (Std.String.split (.order result) (~on "\t")) 1))
            (let inds (if (== body "") (Std.Array.empty) (Std.String.split body (~on ","))))
            (LuaApi.table s (Std.Array.len inds) 0)
            (let (mut position) 1)
            (for (i inds)
              (do
                (let path (Std.Array.at (.entries result) (- (worker_int i) 1)))
                (PV.push_bytes s (Std.Bytes.Slice.drop path (~count 0)))
                (PV.put s -2 position)
                (set position (+ position 1))))
            1))
        ((error (:file_source msg)) (PV.failure s msg)))))

  (fn nfile_all_flags ((s Std.Foreign.C.VoidPtr) (cwd String) (hidden Bool)) (returns Int)
    (do
      (match (TelescopeNativeFiles.acquire cwd (if hidden "1000" "0000") "" (Std.Array.empty))
        (paths
          (do
            (LuaApi.table s (Std.Array.len paths) 0)
            (let (mut index) 1)
            (for (path paths)
              (do
                (PV.push_bytes s (Std.Bytes.Slice.drop path (~count 0)))
                (PV.put s -2 index)
                (set index (+ index 1))))
            1))
        ((error (:file_source msg)) (PV.failure s msg)))))
  (fn nfile_all ((s Std.Foreign.C.VoidPtr) (cwd String)) (returns Int)
    (nfile_all_flags s cwd (!= (PV.bool s 3) 0)))
  (fn ship_cb_search_files ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (match (tuple (nfile_argument s 1) (nfile_argument s 2))
      ((tuple (Std.Option.Some dir) (Std.Option.Some prompt)) (nfile_query s dir prompt))
      (_ (PV.failure s "expected directory and query strings"))))
  (fn luaopen_ship_native_files ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (LuaApi.table s 0 1)
      (LuaApi.bind s "search" "ship_cb_search_files")
      (LuaApi.bind s "find_files" "ship_cb_native_file_mount")
      1))
  (fn (program) files_abi_root ((args (Std.Array String))) (returns Std.Exit)
    ; Retain both native functions in the compiler's ordinary program graph.
    (if (== (Std.Array.len args) 0) Std.Exit.Success
      (Std.Exit.Failure (+ (+ (native_extra_roots) (native_grep_callbacks (LuaApi.null))) (+ (+ (+ (luaopen_ship_native_files (LuaApi.null)) (ship_cb_search_files (LuaApi.null))) (native_api_all (LuaApi.null)))
        (+ (+ (ship_cb_native_file_mount (LuaApi.null)) (ship_cb_native_file_refresh (LuaApi.null)))
          (+ (+ (ship_cb_native_file_next (LuaApi.null)) (ship_cb_native_file_previous (LuaApi.null)))
            (+ (ship_cb_native_file_select (LuaApi.null)) (ship_cb_native_file_close (LuaApi.null)))))))))))
