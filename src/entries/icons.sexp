; nvim-web-devicons is an optional third-party provider, never a runtime
; dependency. The icon occupies its UTF-8 byte range, not its screen width.
(add
  (fn em_icons ((l Std.Foreign.C.VoidPtr) (ctx Int)) (returns Int)
    (do
      (let slot (em_field l ctx "devicons"))
      (if (== (LuaApi.type_at l slot) 0)
        (do
          (NativePicker.set_top l (- slot 1))
          (em_get l -10002 "require")
          (LuaApi.push l "nvim-web-devicons")
          (if (&& (LuaApi.call l 1 1) (== (LuaApi.type_at l slot) 5))
            (do
              (em_get l slot "has_loaded")
              (if (== (LuaApi.type_at l -1) 6) (em_call l 0 1))
              (if (Std.Bool.not (NativePicker.at_bool l -1))
                (do
                  (em_get l slot "setup")
                  (if (== (LuaApi.type_at l -1) 6) (em_call l 0 0))))
              (NativePicker.set_top l slot))
            (do (NativePicker.set_top l (- slot 1)) (LuaApi.boolean l false)))
          (em_copy l ctx "devicons" slot)))
      slot))
  (fn em_request_icon ((l Std.Foreign.C.VoidPtr) (mod Int) (base String) (fallback Bool)) (returns Unit)
    (do
      (em_get l mod "get_icon")
      (em_pushhex l base)
      (if fallback (LuaApi.Raw.lua_pushnil l)
        (em_pushhex l (TelescopePath.extension (entry_bytes base))))
      (let opts (em_table l 0 1))
      (em_boolean l opts "default" fallback)
      (em_call l 3 2)))
  ; Push glyph and group; absent providers yield two nils.
  (fn em_icon ((l Std.Foreign.C.VoidPtr) (ctx Int) (file Int)) (returns Unit)
    (if (|| (em_flag l ctx "disabled" false) (Std.Bool.not (NativePicker.at_bool l file)))
      (do (LuaApi.Raw.lua_pushnil l) (LuaApi.Raw.lua_pushnil l))
      (do
        (let icons (em_icons l ctx))
        (if (Std.Bool.not (NativePicker.at_bool l icons))
          (do (NativePicker.set_top l -2) (LuaApi.Raw.lua_pushnil l) (LuaApi.Raw.lua_pushnil l))
          (do
            (let base (TelescopePath.tail (LuaApi.bytes l file) false))
            (em_request_icon l icons base false)
            (if (Std.Bool.not (NativePicker.at_bool l (+ icons 1)))
              (do
                (NativePicker.set_top l icons)
                (em_request_icon l icons base true)
                (if (Std.Bool.not (NativePicker.at_bool l (+ icons 1)))
                  (do (LuaApi.push l " ") (LuaApi.Raw.lua_replace l (LuaApi.c (+ icons 1)))))))
            (em_config l "color_devicons")
            (let enabled (|| (== (LuaApi.type_at l -1) 0) (NativePicker.at_bool l -1)))
            (NativePicker.set_top l -2)
            (if (Std.Bool.not enabled) (do (NativePicker.set_top l -2) (LuaApi.Raw.lua_pushnil l)))
            (NativePicker.erase l icons))))))
  (fn em_style_number ((l Std.Foreign.C.VoidPtr) (index Int)) (returns Std.Float)
    (if (== (LuaApi.type_at l index) 3) (LuaApi.Raw.lua_tonumber l (LuaApi.c index))
      (do
        ; Numeric strings are legal operands in the 5.1 host VM.
        (em_get l -10002 "tonumber")
        (NativePicker.push_value l index)
        (em_call l 1 1)
        (if (!= (LuaApi.type_at l -1) 3)
          (do (LuaApi.push l "expected a numeric highlight offset") (error :entry_callback)))
        (let value (LuaApi.Raw.lua_tonumber l (LuaApi.c -1)))
        (NativePicker.set_top l -2)
        value)))
  ; Keep the original style tables and replace just their position pair,
  ; including the mutation observable to an external path_display callback.
  (fn em_merge ((l Std.Foreign.C.VoidPtr) (target Int) (styles Int) (offset Std.Float)) (returns Unit)
    (do
      (em_target l styles)
      (let (mut i) 1)
      (let n (NativePicker.length l styles))
      (while (<= i n)
        (do
          (let item (em_geti l styles i))
          (if (== (LuaApi.type_at l item) 0) (set i n)
            (do
              (em_target l item)
              (let coords (em_geti l item 1))
              (em_target l coords)
              (let lo (em_style_number l (em_geti l coords 1)))
              (let hi (em_style_number l (em_geti l coords 2)))
              (NativePicker.set_top l item)
              (let pair (em_table l 2 0))
              (LuaApi.Raw.lua_pushnumber l (+ lo offset))
              (em_puti l pair 1)
              (LuaApi.Raw.lua_pushnumber l (+ hi offset))
              (em_puti l pair 2)
              (em_puti l item 1)
              (NativePicker.push_value l item)
              (em_puti l target (+ 1 (NativePicker.length l target)))))
          (NativePicker.set_top l (- item 1))
          (set i (+ i 1))))))
  (fn em_decorate ((l Std.Foreign.C.VoidPtr) (file Int) (label Int) (styles Int) (grep Bool)) (returns Int)
    (do
      (let glyph (+ 1 (LuaApi.top l)))
      (em_icon l -10006 file)
      (let group (+ glyph 1))
      (if (NativePicker.at_bool l glyph)
        (do
          (em_pushhex l (++ (em_hex l glyph) (++ "20" (em_hex l label))))
          (if (NativePicker.at_bool l group)
            (do
              (let next (em_table l 1 0))
              (let width (NativePicker.length l glyph))
              (em_style l next 0 (if grep width (+ width 1)) group)
              (em_merge l next styles (Std.Float.from_int (+ width 1))))
            (NativePicker.push_value l styles)))
        (do (NativePicker.push_value l label) (NativePicker.push_value l styles)))
      2))
)
