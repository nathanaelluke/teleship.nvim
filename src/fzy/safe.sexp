; Metatable lookups can invoke arbitrary user code. Keep the lookup itself
; inside a protected VM call, not in a frame holding traced Ship allocations.
(add
  (fn ship_cb_safe_index ((address Int)) (returns Int)
    (do
      (let l (LuaApi.pointer (Std.Bits.of_int address)))
      (let one (Std.Foreign.C.Int.from_bits 0x1))
      (if (== (LuaApi.top l) 3)
        (do (LuaApi.Raw.lua_settable l one) 0)
        (do (LuaApi.Raw.lua_gettable l one) 1))))
  (module LuaSafe
    (fn absolute ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Int)
      (if (&& (< index 0) (> index -10000)) (+ (+ (LuaApi.top l) 1) index) index))
    (fn invoke ((l Std.Foreign.C.VoidPtr) (args Int) (results Int)) (returns Unit) (errors :callback)
      (if (Std.Bool.not (LuaApi.call l args results)) (error :callback)))
    (fn bad ((l Std.Foreign.C.VoidPtr) (message String)) (returns Unit) (errors :callback)
      (do (LuaApi.push l message) (error :callback)))
    (fn copy ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Unit)
      (LuaApi.Raw.lua_pushvalue l (LuaApi.c index)))
    ; Preserve __newindex behavior when assigning into a user-owned table.
    ; This helper consumes the value at the top, just like lua_setfield.
    (fn set_field ((l Std.Foreign.C.VoidPtr) (index Int) (key String)) (returns Unit) (errors :callback)
      (do
        (let slot (absolute l index))
        (let value (LuaApi.top l))
        (if (!= (LuaApi.type_at l slot) 5) (bad l "expected a table for field assignment"))
        (let (mut guarded) false)
        (if (!= (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c slot))) 0)
          (do
            (LuaApi.push l "__newindex")
            (LuaApi.Raw.lua_rawget l (LuaApi.c -2))
            (set guarded (> (LuaApi.type_at l -1) 0))
            (LuaApi.pop l 2)))
        (if guarded
          (do
            (let lookup (LuaApi.callback "ship_cb_safe_index"))
            (if (== (Std.Foreign.C.VoidPtr.to_bits lookup) 0x0)
              (bad l "unavailable native field assignment"))
            (LuaApi.Raw.lua_pushcclosure l lookup (LuaApi.c 0))
            (copy l slot)
            (LuaApi.push l key)
            (copy l value)
            (invoke l 3 0))
          (do
            (LuaApi.push l key)
            (copy l value)
            (LuaApi.Raw.lua_rawset l (LuaApi.c slot))))
        (LuaApi.pop l 1)))
    (fn assign ((l Std.Foreign.C.VoidPtr) (index Int) (key String) (value Int))
      (returns Unit) (errors :callback)
      (do
        (let slot (absolute l index))
        (copy l value)
        (set_field l slot key)))
    (fn get_field ((l Std.Foreign.C.VoidPtr) (index Int) (key String)) (returns Unit) (errors :callback)
      (do
        (let slot (absolute l index))
        (if (== (LuaApi.type_at l slot) 5)
          (do
            (LuaApi.push l key)
            (LuaApi.Raw.lua_rawget l (LuaApi.c slot))
            (if (&& (== (LuaApi.type_at l -1) 0)
                (!= (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c slot))) 0))
              (do
                ; Discard the nil and the metatable. __index may be a
                ; function, a table, or an arbitrarily long chain of both.
                (LuaApi.pop l 2)
                (let lookup (LuaApi.callback "ship_cb_safe_index"))
                (if (== (Std.Foreign.C.VoidPtr.to_bits lookup) 0x0)
                  (bad l "unavailable native field lookup"))
                (LuaApi.Raw.lua_pushcclosure l lookup (LuaApi.c 0))
                (copy l slot)
                (LuaApi.push l key)
                (invoke l 2 1))))
          (LuaApi.Raw.lua_pushnil l))))
    (fn result ((l Std.Foreign.C.VoidPtr) (slot Int) (key String)) (returns Int) (errors :callback)
      (do (get_field l slot key) (LuaApi.top l)))
    (fn push_default ((l Std.Foreign.C.VoidPtr) (index Int) (fallback String)) (returns Unit)
      (if (> (LuaApi.type_at l index) 0) (copy l index) (LuaApi.push l fallback)))
    (fn module_table ((l Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors :callback)
      (do
        (LuaApi.get_field l -10002 "require")
        (LuaApi.push l name)
        (invoke l 1 1)
        (LuaApi.top l)))))
