; The raw prompt stays visible in action state; only the filename reaches a
; finder or sorter. Apply coordinates to the selected original entry. A user
; may implement __newindex, so all assignments run under a protected VM call.
(add
  (fn ship_cb_picker_assign ((raw Int)) (returns Int)
    (do
      (LuaApi.Raw.lua_settable (LuaApi.pointer (Std.Bits.of_int raw)) (Std.Foreign.C.Int.from_bits 0x1))
      0)))
(in NativePicker
  (add
    (fn apply_location ((l L) (entry Int)) (returns Unit) (errors :callback)
      (do
        (let location (S.result l 1 "_entry_location"))
        (if (&& (check_table l entry) (check_table l location))
          (for (key ["lnum" "col" "colend"])
            (do
              (A.Raw.lua_pushcclosure l (A.callback l "ship_cb_picker_assign") (A.c 0))
              (push_value l entry) (A.push l key) (A.get_field l location key)
              (S.invoke l 3 0))))
        (A.pop l 1)))
    (fn parse_location ((l L) (prompt Int)) (returns Unit) (errors :callback)
      (do
        (clear l 1 "_prompt_location")
        (clear l 1 "_entry_location")
        (if (bool_field l 1 "__locations_input")
          (do
            (loader_fn l "telescope.utils" "__separate_file_path_location")
            (push_value l prompt) (S.invoke l 1 3)
            (let col (A.top l))
            (let row (- col 1))
            (if (|| (at_bool l row) (at_bool l col))
              (do
                (A.table l 0 2)
                (assign l (A.top l) "row" row) (assign l (A.top l) "col" col)
                (A.set_field l 1 "_prompt_location")
                (let x (at_int l col)) (let y (at_int l row))
                (A.table l 0 3)
                (let location (A.top l))
                (set_number l location "lnum" y)
                (set_number l location "col" (if (> x 0) x 1))
                (set_number l location "colend" (if (> x 0) (+ x 1) 0))
                (A.set_field l 1 "_entry_location")))
            (A.pop l 2)
            (A.Raw.lua_replace l (A.c prompt))))
        (A.get_field l 1 "_prompt_location")
        (global_write l "prompt_location" (A.top l))
        (A.pop l 1)))))
