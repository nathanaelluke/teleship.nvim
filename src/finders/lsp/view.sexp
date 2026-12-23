; Construct normal public pickers, including user-provided entry makers,
; previewers, sorters and layout options. A dynamic symbol search delivers
; entries asynchronously using the public finder callback contract.
(in NativePicker
  (add
    ; Generic custom mappers often omit symbol_type. Fill only the missing
    ; sorter tag and return their exact object, preserving fields/metatables.
    (fn ls_custom_symbol ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (push_value l -10006)
        (push_value l 1)
        (finder_call l 1 1)
        (let entry (LuaApi.top l))
        (if (&& (check_table l entry) (Std.Bool.not (finder_flag l entry "symbol_type")))
          (do
            (let kind (history_action_field l 1 "kind"))
            (history_action_write l entry "symbol_type" kind)
            (set_top l entry)))
        1))
    (fn ls_entry ((l Std.Foreign.C.VoidPtr) (opts Int) (op Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (finder_get l opts "entry_maker")
        (if (Std.Bool.not (at_bool l -1))
          (do
            (LuaApi.pop l 1)
            (history_action_func l "telescope.make_entry"
              (if (ls_symbols op) "gen_from_lsp_symbols" "gen_from_quickfix"))
            (push_value l opts)
            (finder_call l 1 1))
          (if (|| (== op 5) (== op 6))
            (do
              (histo_callback l 27 (LuaApi.top l))
              (erase l -2))))))
    (fn ls_maps ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (if (check_callback l 2)
          (do
            (push_value l 2)
            (LuaApi.push l "i")
            (LuaApi.push l "<c-space>")
            (history_action_func l "telescope.actions" "to_fuzzy_refine")
            (finder_call l 3 0)))
        (LuaApi.boolean l true)
        1))
    (fn ls_dynamic ((l Std.Foreign.C.VoidPtr)) (returns Int) (errors :finder_callback)
      (do
        (set_top l 4)
        (if (Std.Bool.not (&& (check_callback l 3) (check_callback l 4)))
          (finder_raise l "expected dynamic finder callbacks"))
        (ls_start l -10006 2 3 4)
        0))
    (fn ls_finder ((l Std.Foreign.C.VoidPtr) (session Int) (opts Int) (op Int)
                   (rows Int)) (returns Int) (errors :finder_callback)
      (do
        (if (!= op 7) (history_action_func l "telescope.finders" "new_table"))
        (LuaApi.table l 0 3)
        (let fields (LuaApi.top l))
        (ls_entry l opts op)
        (LuaApi.set_field l fields "entry_maker")
        (if (== op 7)
          (do
            (histo_callback l 20 session)
            (LuaApi.set_field l fields "close")
            (LuaApi.table l 0 1)
            (histo_callback l 23 session)
            (LuaApi.set_field l -2 "__call")
            (let _ (LuaApi.Raw.lua_setmetatable l (LuaApi.c fields))))
          (do
            (assign l fields "results" rows)
            (finder_call l 1 1)))
        (assign l session "finder" -1)
        (LuaApi.top l)))
    (fn ls_sorter ((l Std.Foreign.C.VoidPtr) (values Int) (opts Int) (op Int))
      (returns Unit) (errors :finder_callback)
      (do
        (let pre (|| (== op 5) (== op 6)))
        (if pre
          (do
            (finder_get l values "prefilter_sorter")
            (LuaApi.table l 0 2)
            (LuaApi.push l "symbol_type")
            (LuaApi.set_field l -2 "tag")))
        (finder_get l values "generic_sorter")
        (push_value l opts)
        (finder_call l 1 1)
        (if pre
          (do
            (LuaApi.set_field l -2 "sorter")
            (finder_call l 1 1)))))
    (fn ls_mount ((l Std.Foreign.C.VoidPtr) (session Int) (rows Int)) (returns Unit)
      (errors :finder_callback)
      (do
        (let base (LuaApi.top l))
        (let op (int_field l session "op"))
        (let opts (history_action_field l session "opts"))
        (let values (history_action_field l session "defaults"))
        ; Workspace entry/preview/sorter factories can observe the exact
        ; opt-out value. Document and dynamic symbols do not set this key.
        (if (== op 6)
          (do
            (let prior (history_action_field l opts "ignore_filename"))
            (if (== (LuaApi.type_at l prior) 0)
              (do
                (LuaApi.boolean l false)
                (history_action_write l opts "ignore_filename" -1)))
            (set_top l values)))
        (let finder (ls_finder l session opts op rows))
        (history_action_func l "telescope.pickers" "new")
        (push_value l opts)
        (LuaApi.table l 0 7)
        (let defaults (LuaApi.top l))
        (LuaApi.push l (ls_title op))
        (LuaApi.set_field l defaults "prompt_title")
        (assign l defaults "finder" finder)
        (if (ls_flag l opts "previewer" true)
          (do
            (finder_get l values "qflist_previewer")
            (push_value l opts)
            (finder_call l 1 1)
            (LuaApi.set_field l defaults "previewer")))
        (ls_sorter l values opts op)
        (LuaApi.set_field l defaults "sorter")
        (if (|| (< op 6) (> op 7))
          (do
            (set_flag l defaults "push_cursor_on_edit" true)
            (set_flag l defaults "push_tagstack_on_edit" true)))
        (if (== op 7) (finder_method l defaults "attach_mappings" 24))
        (finder_call l 2 1)
        (let picker (LuaApi.top l))
        (assign l session "picker" picker)
        (history_action_method l picker "find")
        (finder_call l 1 0)
        (set_top l base)))))
