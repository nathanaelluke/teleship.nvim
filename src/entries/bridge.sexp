; Errors cross Lua VM frames by longjmp. The actual Lua-facing procedures
; contain no live Ship roots. Allocating dispatch returns first, converting a
; protected callback failure into a negative result count, keeping the original
; arbitrary Lua error object on the stack.
(add
  (module (foreign "C") EmInvoke
    (fn display ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_display_inner"))
    (fn entry ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_entry_inner"))
    (fn from ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_from_inner")))
  (fn ship_cb_display_inner ((raw Int)) (returns Int)
    (match (em_display_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :entry_callback) -1)))
  (fn luaopen_telescope_pickers_entry_display ((raw Int)) (returns Int)
    (if (em_is_lookup raw) (em_index_thunk raw) (LuaApi.finish raw (EmInvoke.display raw))))
  (fn ship_cb_entry_inner ((raw Int)) (returns Int)
    (match (em_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :entry_callback) -1)))
  (fn ship_cb_from_inner ((raw Int)) (returns Int)
    (match (em_from_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :entry_callback) -1)))
  ; -10003 is lua_upvalueindex(1) on LuaJIT 5.1. The explicit bit pattern
  ; keeps this branch allocation-free including all C int conversions.
  (fn em_is_lookup ((raw Int)) (returns Bool)
    (== (LuaApi.Raw.lua_tointeger (LuaApi.pointer (Std.Bits.of_int raw))
                                   (Std.Foreign.C.Int.from_bits 0xffffd8ed)) 102))
  (fn em_index_thunk ((raw Int)) (returns Int)
    (do
      (LuaApi.Raw.lua_gettable (LuaApi.pointer (Std.Bits.of_int raw)) (Std.Foreign.C.Int.from_bits 0x1))
      1))
  (fn luaopen_telescope_make_entry ((raw Int)) (returns Int)
    (if (em_is_lookup raw) (em_index_thunk raw) (LuaApi.finish raw (EmInvoke.entry raw))))
  (fn luaopen_telescope_from_entry ((raw Int)) (returns Int)
    (if (em_is_lookup raw) (em_index_thunk raw) (LuaApi.finish raw (EmInvoke.from raw))))
  ; For an ordinary table, avoid an extra VM call. A metatable may execute an
  ; arbitrary __index callback, so protect that branch just like entry_index.
  (fn em_lookup ((l Std.Foreign.C.VoidPtr) (src Int)) (returns Unit)
    (do
      (let key (LuaApi.top l))
      (let (mut direct) false)
      (if (== (LuaApi.type_at l src) 5)
        (do
          (NativePicker.push_value l key)
          (LuaApi.rawget l (LuaApi.c src))
          (if (!= (LuaApi.type_at l -1) 0)
            (set direct true)
            (if (== (LuaApi.integer (LuaApi.Raw.lua_getmetatable l (LuaApi.c src))) 0)
              (set direct true)
              (NativePicker.set_top l key)))))
      (if (Std.Bool.not direct)
        (do
          (em_closure l 102 0 0)
          (NativePicker.push_value l src)
          (NativePicker.push_value l key)
          (em_call l 2 1)))
      (LuaApi.Raw.lua_replace l (LuaApi.c key))))
)
