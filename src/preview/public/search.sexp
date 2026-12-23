; Symbol navigation and literal tag searches. Ctags text is data, never an
; Ex command. Starting from a tag's source line disambiguates duplicates.
(add
  (module PreviewSearch
    (fn supported ((kind String)) (returns Bool)
      (|| (== kind "ctags") (|| (== kind "help") (== kind "builtin"))))
    (fn setup ((s Std.Foreign.C.VoidPtr) (kind String) (args Int) (path Int)) (returns Unit)
      (errors (:preview String))
      (if (supported kind)
        (do
          (if (== kind "help") (PreviewSource.put_bool s args "_help" true))
          (if (== kind "ctags") (PreviewSource.put_str s args "hl_group" "TelescopePreviewMatch"))
          (let query
            (match kind
              ("ctags"
                (do
                  (PV.optional s 2 (if (PreviewClass.has s 2 "pattern") "pattern" "scode"))
                  (let data (LuaApi.bytes s -1))
                  (LuaApi.pop s 1)
                  (if (== (Std.Bytes.len data) 0) "" (TelescopeTags.search data))))
              ("help" (do
                (let cmd (PreviewSource.str_option s 2 "cmd" ""))
                (if (== cmd "") "" (TelescopePreview.search_query "help" cmd ""))))
              (_
                (do
                  (PV.field s "fn" "fnamemodify")
                  (NativePicker.push_value s path)
                  (LuaApi.push s ":h:t")
                  (PV.call s 2 1)
                  (let scope (LuaApi.text s -1))
                  (LuaApi.pop s 1)
                  (TelescopePreview.search_query "builtin" (PreviewSource.str_option s 2 "text" "") scope)))))
          (if (!= query "")
            (do
              (LuaApi.Raw.lua_pushlstring s (TelescopePreview.bytes query))
              (LuaApi.set_field s args "_query")
              (PreviewSource.put_bool s args "_backwards" (== (PreviewSource.str_option s 2 "direction" "") "?"))
              (PV.optional s 2 "value")
              (let line (PreviewSource.int_option s 2 "lnum" 0))
              (let fallback (PreviewSource.int_option s -1 "source_lnum" (if (> line 1) line 0)))
              (LuaApi.pop s 1)
              (PreviewSource.put_int s args "_hint" (PreviewSource.int_option s 2 "source_line"
                (PreviewSource.int_option s 2 "source_lnum" fallback))))))))
    (fn execute ((s Std.Foreign.C.VoidPtr) (buf Int) (opts Int)) (returns Unit)
      (errors (:preview String))
      (do
        (let win (PreviewSource.int_option s opts "winid" -1))
        (if (PreviewBuffers.valid_window s win)
          (do
            (if (NativePreview.shows s win buf)
              (do
                (PV.api s "nvim_win_call")
                (LuaApi.Raw.lua_pushinteger s win)
                (NativePicker.push_value s opts)
                (LuaApi.Raw.lua_pushinteger s buf)
                (PreviewClass.capture s "ship_cb_previewer_search" 2)
                (PV.call s 2 0)))))))
    (fn locate ((s Std.Foreign.C.VoidPtr) (opts Int) (flags String) (stop Int)) (returns (tuple Int Int))
      (do
        (PV.field s "fn" "searchpos")
        (PV.optional s opts "_query")
        (LuaApi.push s flags)
        (LuaApi.Raw.lua_pushinteger s stop)
        (LuaApi.Raw.lua_pushinteger s 100)
        (if (&& (LuaApi.call s 4 1) (NativePicker.check_table s -1))
          (do
            (NativePicker.at s -1 1)
            (NativePicker.at s -2 2)
            (let row (NativePicker.at_int s -2))
            (let col (NativePicker.at_int s -1))
            (LuaApi.pop s 3)
            (tuple row col))
          (do (LuaApi.pop s 1) (tuple 0 0)))))
    (fn run ((s Std.Foreign.C.VoidPtr) (opts Int) (buf Int)) (returns Unit)
      (errors (:preview String))
      (do
        (let back (PreviewSource.bool_option s opts "_backwards" false))
        (let hint (PreviewSource.int_option s opts "_hint" 0))
        (let count (NativePreview.line_count s buf))
        (let near (&& (> hint 0) (<= hint count)))
        (let first (if near hint (if back count 1)))
        (PV.api s "nvim_win_set_cursor")
        (LuaApi.Raw.lua_pushinteger s 0)
        (NativePreview.position s first (if back 2147483646 0))
        (PV.call s 2 0)
        (let flags (++ (if back "bc" "c") (if near "w" "W")))
        (let (tuple row col) (locate s opts flags 0))
        (if (> row 0)
          (do
            (let (tuple ignored last) (locate s opts "cneW" row))
            (let ns (PreviewFile.clear s buf))
            (PV.field s "hl" "range")
            (LuaApi.Raw.lua_pushinteger s buf)
            (LuaApi.Raw.lua_pushinteger s ns)
            (LuaApi.push s "TelescopePreviewMatch")
            (NativePreview.position s (- row 1) (- col 1))
            (NativePreview.position s (- row 1) (if (> last 0) last -1))
            (PV.call s 5 0)
            (PreviewSource.normal s "zz")
            (PV.call s 2 0))))))
  (fn ship_cb_previewer_search ((s Std.Foreign.C.VoidPtr)) (returns Int)
    (match (PreviewSearch.run s -10003 (NativePicker.at_int s -10004))
      (_ 0) ((error (:preview reason)) (PV.failure s reason)))))
