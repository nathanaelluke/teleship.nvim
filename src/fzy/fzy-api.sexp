; The two upvalues identify a public operation and the path separator, not
; a pointer to Ship memory. Calls may outlive a module cache entry.
(add
  (module NativeFzy
    (fn separator ((l Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let base (LuaApi.top l))
        ; Stock Telescope runs with Plenary's platform separator. The
        ; standalone Linux runtime must award the same slash bonus even
        ; without Plenary; preserve an explicit single-byte override.
        (let (mut sep) 47)
        (LuaApi.get_field l -10002 "require")
        (LuaApi.push l "plenary.path")
        (if (&& (LuaApi.call l 1 1) (== (LuaApi.type_at l -1) 5))
          (do
            (LuaApi.push l "path")
            (LuaApi.rawget l (LuaApi.c -2))
            (if (== (LuaApi.type_at l -1) 5)
              (do
                (LuaApi.push l "sep")
                (LuaApi.rawget l (LuaApi.c -2))
                (let bytes (LuaApi.bytes l -1))
                (if (== (Std.Bytes.len bytes) 1)
                  (set sep (Std.Byte.to_int (Std.Bytes.at bytes 0))))))))
        (LuaApi.Raw.lua_settop l (LuaApi.c base))
        sep))

    ; Positions arrive last one first.
    (fn push_positions ((l Std.Foreign.C.VoidPtr) (reversed (Std.Array.Buf Int))) (returns Unit)
      (do
        (let count (Std.Array.Buf.len reversed))
        (LuaApi.table l count 0)
        (let (mut i) 1)
        (while (<= i count)
          (do
            (LuaApi.Raw.lua_pushinteger l (Std.Array.Buf.at reversed (- count i)))
            (LuaApi.rawseti l (LuaApi.c -2) (LuaApi.c i))
            (set i (+ i 1))))))

    (fn apply ((l Std.Foreign.C.VoidPtr) (op Int) (sep Int)) (returns Int)
      (do
        (let a (LuaApi.bytes l 1))
        (let b (LuaApi.bytes l 2))
        (let n (Std.Bytes.len a))
        (let m (Std.Bytes.len b))
        (match op
          (0 (do (LuaApi.boolean l (fzy_has_match a b n m)) 1))
          (3 (do (LuaApi.Raw.lua_pushnumber l (fzy_rank a b sep)) 1))
          (_
            (do
              (let need_score (!= op 2))
              (let need_trace (!= op 1))
              (let (mut score) Std.Float.negative_infinity)
              (let (mut positions) (Std.Array.Buf.new))
              ; Pinned fzy treats any equal-length, nonempty input as exact
              ; unless the caller prefiltered with has_match.
              (if (Std.Bool.not (fzy_unscored n m))
                (if (== n m)
                  (do
                    (set score Std.Float.infinity)
                    (if need_trace
                      (do
                        (let (mut i) n)
                        (while (> i 0) (do (Std.Array.Buf.push positions i) (set i (- i 1)))))))
                  (if (fzy_has_match a b n m)
                    (do
                      (let trace (Std.Bytes.Buf.new (~capacity (if need_trace (* n m) 0))))
                      (set score (fzy_compute a b sep n m need_trace trace (Std.Array.Buf.new (~capacity (* 2 m)))))
                      (if need_trace (set positions (fzy_traceback trace n m)))))))
              (if need_score (LuaApi.Raw.lua_pushnumber l score))
              (if need_trace (push_positions l positions))
              (if (== op 4) 2 1))))))

    (fn install ((l Std.Foreign.C.VoidPtr) (address Std.Foreign.C.VoidPtr)
                 (sep Int) (id Int) (key String)) (returns Unit)
      (do
        (LuaApi.Raw.lua_pushinteger l id)
        (LuaApi.Raw.lua_pushinteger l sep)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 2))
        (LuaApi.set_field l -2 key))))

  (fn ship_cb_fzy ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let op (LuaApi.safe_lua_int l -10003))
      (match op
        (5 (do (LuaApi.Raw.lua_pushnumber l Std.Float.negative_infinity) 1))
        (6 (do (LuaApi.Raw.lua_pushnumber l Std.Float.infinity) 1))
        (7 (do (LuaApi.Raw.lua_pushnumber l -10.25) 1))
        (_ (if (&& (== (LuaApi.type_at l 1) 4) (== (LuaApi.type_at l 2) 4))
             (NativeFzy.apply l op (LuaApi.safe_lua_int l -10004))
             (do
               (LuaApi.Raw.lua_pushnil l)
               (LuaApi.push l "fzy expects two byte strings")
               2))))))

  (fn luaopen_telescope_algos_fzy ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (let sep (NativeFzy.separator l))
      (let address (LuaApi.callback l "ship_cb_fzy"))
      (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0)
        (do (LuaApi.Raw.lua_pushnil l) (LuaApi.push l "missing native fzy callback") 2)
        (do
          (LuaApi.table l 0 8)
          (NativeFzy.install l address sep 0 "has_match")
          (NativeFzy.install l address sep 1 "score")
          (NativeFzy.install l address sep 2 "positions")
          (NativeFzy.install l address sep 3 "rank")
          (NativeFzy.install l address sep 4 "both")
          (NativeFzy.install l address sep 5 "get_score_min")
          (NativeFzy.install l address sep 6 "get_score_max")
          (NativeFzy.install l address sep 7 "get_score_floor")
          1)))))
