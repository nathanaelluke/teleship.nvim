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
  (fn ship_cb_safe_next ((address Int)) (returns Int)
    (do
      (let l (LuaApi.pointer (Std.Bits.of_int address)))
      (if (== (LuaApi.integer (LuaApi.Raw.lua_next l (Std.Foreign.C.Int.from_bits 0x1))) 0) 0 2)))
  (fn ship_cb_safe_concat ((address Int)) (returns Int)
    (do
      (let l (LuaApi.pointer (Std.Bits.of_int address)))
      (LuaApi.Raw.lua_concat l (LuaApi.Raw.lua_gettop l))
      1))
  (module LuaSafe
    (fn invoke ((l Std.Foreign.C.VoidPtr) (args Int) (results Int)) (returns Unit) (errors :callback)
      (if (Std.Bool.not (LuaApi.call l args results)) (error :callback)))
    (fn bad ((l Std.Foreign.C.VoidPtr) (message String)) (returns Unit) (errors :callback)
      (do (LuaApi.push l message) (error :callback)))
    ; Preserve __newindex behavior when assigning into a user-owned table.
    ; This helper consumes the value at the top, just like lua_setfield.
    (fn set_field ((l Std.Foreign.C.VoidPtr) (index Int) (key String)) (returns Unit) (errors :callback)
      (do
        (let slot (LuaApi.absolute l index))
        (let value (LuaApi.top l))
        (if (!= (LuaApi.type_at l slot) 5) (bad l "expected a table for field assignment"))
        (let (mut guarded) false)
        (if (!= (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c slot))) 0)
          (do
            (LuaApi.push l "__newindex")
            (LuaApi.rawget l (LuaApi.c -2))
            (set guarded (> (LuaApi.type_at l -1) 0))
            (LuaApi.pop l 2)))
        (if guarded
          (do
            (push_safe_index l)
            (NativePicker.push_value l slot)
            (LuaApi.push l key)
            (NativePicker.push_value l value)
            (invoke l 3 0))
          (do
            (LuaApi.push l key)
            (NativePicker.push_value l value)
            (LuaApi.rawset l (LuaApi.c slot))))
        (LuaApi.pop l 1)))
    (fn assign ((l Std.Foreign.C.VoidPtr) (index Int) (key String) (value Int))
      (returns Unit) (errors :callback)
      (do
        (let slot (LuaApi.absolute l index))
        (NativePicker.push_value l value)
        (set_field l slot key)))
    ; One closure per VM, kept in the registry instead of a fresh closure per
    ; protected lookup.
    (fn push_safe_index ((l Std.Foreign.C.VoidPtr)) (returns Unit) (errors :callback)
      (do
        (LuaApi.push l "telescope.ship_safe_index")
        (LuaApi.rawget l (LuaApi.c -10000))
        (if (!= (LuaApi.type_at l -1) 6)
          (do
            (LuaApi.pop l 1)
            (let lookup (LuaApi.callback l "ship_cb_safe_index"))
            (if (== (Std.Foreign.C.VoidPtr.to_bits lookup) 0x0)
              (bad l "unavailable native field lookup"))
            (LuaApi.Raw.lua_pushcclosure l lookup (LuaApi.c 0))
            (LuaApi.push l "telescope.ship_safe_index")
            (NativePicker.push_value l -2)
            (LuaApi.rawset l (LuaApi.c -10000))))))
    ; The stock __index of gen_from_file (make_entry op 13), gen_from_string
    ; (op 4) and set_default_entry_mt (op 3) only does raw reads unless
    ; opts.entry_index is set or, for files, the key is "path". Resolve those
    ; raw cases here; any other case returns false with the stack unchanged so
    ; the caller runs the real metamethod, protected.
    (fn native_index ((l Std.Foreign.C.VoidPtr) (cur Int) (key String)) (returns Bool)
      (do
        (let base (LuaApi.top l))
        (let handler (LuaApi.Raw.lua_tocfunction l (LuaApi.c base)))
        (let stock (LuaApi.callback l "luaopen_telescope_make_entry"))
        (if (|| (== (Std.Foreign.C.VoidPtr.to_bits stock) 0x0)
                (!= (Std.Foreign.C.VoidPtr.to_bits handler) (Std.Foreign.C.VoidPtr.to_bits stock)))
          false
          (do
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c base) (LuaApi.c 1)))
            (let op (if (== (LuaApi.type_at l -1) 3) (LuaApi.safe_lua_int l -1) -1))
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c base) (LuaApi.c 3)))
            (let opts (LuaApi.top l))
            (let opts_kind (LuaApi.type_at l opts))
            (let plain_opts
              (if (|| (== opts_kind 0) (&& (== opts_kind 1) (== (LuaApi.integer (LuaApi.Raw.lua_toboolean l (LuaApi.c opts))) 0)))
                true
                (if (!= opts_kind 5) false
                  (do
                    (LuaApi.push l "entry_index")
                    (LuaApi.rawget l (LuaApi.c opts))
                    (let raw_kind (LuaApi.type_at l -1))
                    (let falsy (== (LuaApi.integer (LuaApi.Raw.lua_toboolean l (LuaApi.c -1))) 0))
                    (LuaApi.pop l 1)
                    (if (!= raw_kind 0) falsy
                      (if (!= (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c opts))) 0)
                        (do (LuaApi.pop l 1) false)
                        true))))))
            (let _ (LuaApi.Raw.lua_getupvalue l (LuaApi.c base) (LuaApi.c 4)))
            (let ctx (LuaApi.top l))
            (if (|| (Std.Bool.not plain_opts) (|| (< op 3) (&& (> op 4) (!= op 13))))
              (do (LuaApi.Raw.lua_settop l (LuaApi.c base)) false)
            (if (== op 4)
              (do
                (if (|| (== key "ordinal") (== key "value") (== key "display"))
                  (LuaApi.rawgeti l (LuaApi.c cur) (LuaApi.c 1))
                  (LuaApi.Raw.lua_pushnil l))
                true)
            (if (|| (!= (LuaApi.type_at l ctx) 5)
                    (if (== op 13) (== key "path") (LuaApi.has_metatable l (LuaApi.c ctx))))
              (do (LuaApi.Raw.lua_settop l (LuaApi.c base)) false)
            (if (== op 3)
              (do
                (LuaApi.push l key)
                (LuaApi.rawget l (LuaApi.c ctx))
                ; Kept on the entry, so the next read finds it there.
                (if (!= (LuaApi.integer (LuaApi.Raw.lua_toboolean l (LuaApi.c -1))) 0)
                  (do
                    (LuaApi.push l key)
                    (NativePicker.push_value l -2)
                    (LuaApi.rawset l (LuaApi.c cur))))
                true)
              (do
                (LuaApi.push l "mt")
                (LuaApi.rawget l (LuaApi.c ctx))
                (let mt (LuaApi.top l))
                (if (!= (LuaApi.type_at l mt) 5)
                  (do (LuaApi.Raw.lua_settop l (LuaApi.c base)) false)
                  (do
                    (LuaApi.push l key)
                    (LuaApi.rawget l (LuaApi.c mt))
                    (if (== (LuaApi.integer (LuaApi.Raw.lua_toboolean l (LuaApi.c -1))) 0)
                      (do
                        (LuaApi.pop l 1)
                        (if (|| (== key "ordinal") (== key "value") (== key "filename"))
                          (LuaApi.rawgeti l (LuaApi.c cur) (LuaApi.c 1))
                          (LuaApi.Raw.lua_pushnil l))))
                    true)))))))))))
    ; Plain-table __index chains are walked with raw reads, exactly as the
    ; VM would. Only a function (or other non-table) __index runs, protected.
    (fn get_field ((l Std.Foreign.C.VoidPtr) (index Int) (key String)) (returns Unit) (errors :callback)
      (do (let _ (get_field_pure l index key)) ()))
    ; Same as get_field; false when a Lua __index metamethod had to run.
    (fn get_field_pure ((l Std.Foreign.C.VoidPtr) (index Int) (key String)) (returns Bool) (errors :callback)
      (do
        (let (mut pure) true)
        (let slot (LuaApi.absolute l index))
        (if (== (LuaApi.type_at l slot) 5)
          (do
            (LuaApi.push l key)
            (let k (LuaApi.top l))
            (NativePicker.push_value l k)
            (LuaApi.rawget l (LuaApi.c slot))
            (if (== (LuaApi.type_at l -1) 0)
              (do
                (LuaApi.pop l 1)
                (let (mut cur) slot)
                (let (mut depth) 0)
                (let (mut done) false)
                (while (Std.Bool.not done)
                  (if (== (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c cur))) 0)
                    (do (LuaApi.Raw.lua_pushnil l) (set done true))
                    (do
                      (LuaApi.push l "__index")
                      (LuaApi.rawget l (LuaApi.c -2))
                      (let kind (LuaApi.type_at l -1))
                      (if (== kind 0) (set done true)
                        (if (&& (== kind 5) (< depth 100))
                          (do
                            (NativePicker.push_value l k)
                            (LuaApi.rawget l (LuaApi.c -2))
                            (if (!= (LuaApi.type_at l -1) 0) (set done true)
                              (do
                                (LuaApi.pop l 1)
                                (set cur (LuaApi.top l))
                                (set depth (+ depth 1)))))
                          (if (&& (== kind 6) (native_index l cur key)) (set done true)
                          (do
                            (LuaApi.pop l 1)
                            (push_safe_index l)
                            (NativePicker.push_value l cur)
                            (NativePicker.push_value l k)
                            (invoke l 2 1)
                            (set pure false)
                            (set done true))))))))
                (LuaApi.Raw.lua_replace l (LuaApi.c k))
                (LuaApi.Raw.lua_settop l (LuaApi.c k)))
              (do
                (LuaApi.Raw.lua_replace l (LuaApi.c k))
                (LuaApi.Raw.lua_settop l (LuaApi.c k)))))
          (LuaApi.Raw.lua_pushnil l))
        pure))
    (fn result ((l Std.Foreign.C.VoidPtr) (slot Int) (key String)) (returns Int) (errors :callback)
      (do (get_field l slot key) (LuaApi.top l)))
    (fn module_table ((l Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors :callback)
      (do
        (LuaApi.get_field l -10002 "require")
        (LuaApi.push l name)
        (invoke l 1 1)
        (LuaApi.top l)))
    (fn truth ((l Std.Foreign.C.VoidPtr) (slot Int) (key String)) (returns Bool) (errors :callback)
      (do
        (get_field l slot key)
        (let value (NativePicker.at_bool l -1))
        (LuaApi.pop l 1)
        value))
    ; A callback with its operation number and one owner as upvalues.
    (fn closure ((l Std.Foreign.C.VoidPtr) (symbol String) (op Int) (owner Int)) (returns Unit) (errors :callback)
      (do
        (let address (LuaApi.callback l symbol))
        (if (== (Std.Foreign.C.VoidPtr.to_bits address) 0x0) (bad l "missing native callback"))
        (NativePicker.push_int l op)
        (NativePicker.push_value l owner)
        (LuaApi.Raw.lua_pushcclosure l address (LuaApi.c 2))))))
