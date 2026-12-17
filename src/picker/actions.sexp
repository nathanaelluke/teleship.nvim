; Canonical action names and command plans are shared with the pure Ship
; action catalog. Every binding is a native C closure on an opaque Lua value.
(in NativePicker
  (add
    (fn push_named_action ((l L) (module_out Int) (op Int) (name String)) (returns Unit)
      (do
        (let loader (- module_out 1))
        (push_int l op)
        (push_value l loader) (push_value l module_out)
        (A.push l name)
        (A.Raw.lua_pushcclosure l (A.Raw.lua_tocfunction l (A.c loader)) (A.c 4))))
    (fn name_action ((l L) (raw Int) (op Int) (name String) (data String) (history_hook Bool))
        (returns Unit)
      (do
        (if history_hook
          (do
            (A.table l 0 2)
            (push_named_action l raw 2 name) (A.set_field l -2 "pre")
            (push_named_action l raw op data) (A.set_field l -2 "action"))
          (push_named_action l raw op data))
        (A.set_field l raw name)))
    (fn actions_exports ((l L)) (returns Int) (errors :callback)
      (if (capture l)
        (do
          (A.table l 0 90)
          (let raw (A.top l))
          (for (record (Std.String.split (TelescopeAction.catalog) (~on ";")))
            (match (Std.String.split record (~on ":"))
              ([key kind (.. _)] (name_action l raw 1 key record (Std.String.starts_with kind (~prefix "+"))))
              (_ (S.bad l "Invalid Ship action catalog"))))
          (for (name ["close" "_close" "close_pum" "center" "nop" "open_qflist" "open_loclist"
                "insert_original_cword" "insert_original_cWORD" "insert_original_cfile" "insert_original_cline"
                "edit_command_line" "set_command_line" "edit_search_line" "set_search_line" "insert_symbol"
                "insert_symbol_i" "insert_value" "mouse_click" "double_mouse_click" "complete_tag"
                "to_fuzzy_refine" "which_key" "delete_mark" "delete_buffer" "remove_selected_picker"])
            (name_action l raw 3 name name false))
          (for (name ["git_create_branch" "git_apply_stash" "git_checkout" "git_switch_branch"
                "git_track_branch" "git_rename_branch" "git_delete_branch" "git_merge_branch"
                "git_rebase_branch" "git_reset_mixed" "git_reset_soft" "git_reset_hard"
                "git_checkout_current_buffer" "git_staging_toggle"])
            (name_action l raw 4 name name false))
          (for (name ["paste_register" "edit_register"]) (name_action l raw 5 name name false))
          (A.table l 0 1)
          (push_named_action l raw 6 "") (A.set_field l -2 "__index")
          (metatable l raw)
          (transform_actions l))
        (failure l "Cannot capture native actions entry point")))
    (fn call_history ((l L) (picker Int) (key String) (out Int)) (returns Unit) (errors :callback)
      (do
        (loader_fn l "telescope.actions.state" "get_current_history")
        (S.invoke l 0 1)
        (let hist (A.top l))
        (if (check_table l hist)
          (do
            (S.get_field l hist key) (push_value l hist)
            (global_read l "current_line")
            (if (<= (A.type_at l -1) 0) (do (A.pop l 1) (A.push l "")))
            (push_value l picker)
            (S.invoke l 3 out)
            (erase l hist))
          (do (A.pop l 1) (if (> out 0) (A.Raw.lua_pushnil l))))))
    (fn bulk_marks ((l L) (picker Int) (kind String)) (returns Int) (errors :callback)
      (do
        (let entries (collect_entries l picker false))
        (let multi (S.result l picker "_multi"))
        (let op (match kind ("add" 4) ("drop" 5) (_ 6)))
        (let (mut i) 0)
        (while (< i (length l entries))
          (do
            (set i (+ i 1))
            (at l entries i)
            (let item (A.top l))
            (mark_entries l multi)
            (push_value l item) (key_get l -2)
            (let marked (at_bool l -1)) (A.pop l 2)
            (if (|| (!= op 4) (Std.Bool.not marked)) (assign_mark l multi item op))
            (A.pop l 1)))
        (method_if l picker "_redraw_selection" [])
        0))
    (fn catalog_action ((l L) (record String)) (returns Int) (errors :callback)
      (do
        (set_top l 1)
        (let picker (action_picker l))
        (match (Std.String.split record (~on ":"))
          ([_ "+select" kind] (do (A.push l kind) (set_call l "select" (A.top l))))
          ([_ "edit" command] (do (A.push l command) (set_call l "edit" (A.top l))))
          ([_ "shift" sign] (do (push_int l (if (== sign "1") 1 -1)) (set_call l "shift_selection" (A.top l))))
          ([_ "step" kind]
            (do
              (let asc (== (field_string l picker "sorting_strategy") "ascending"))
              (push_int l (scroll_position (if (== kind "better") 5 6) asc 0 0))
              (set_call l "shift_selection" (A.top l))))
          ([_ "jump" kind]
            (do
              (let asc (== (field_string l picker "sorting_strategy") "ascending"))
              (let manager (S.result l picker "manager"))
              (S.get_field l manager "num_results") (push_value l manager) (S.invoke l 1 1)
              (let pos (match kind ("top" 2) ("middle" 3) (_ 4)))
              (push_int l (scroll_position pos asc (int_field l picker "max_results") (at_int l -1)))
              (method_if l picker "set_selection" [(A.top l)])
              0))
          ([key "mark" _]
            (do
              (S.get_field l picker "get_selection_row") (push_value l picker) (S.invoke l 1 1)
              (method_if l picker key [(A.top l)]) 0))
          ([_ "bulk" kind] (bulk_marks l picker kind))
          ([_ "cycle" sign]
            (do (push_int l (if (== sign "1") 1 -1)) (method_if l picker "cycle_previewers" [(A.top l)]) 0))
          ([_ "scroll" key sign]
            (do (push_int l (if (== sign "1") 1 -1)) (set_call l key (A.top l))))
          ([_ "history" key on_empty]
            (do
              (call_history l picker key 1)
              (let item (A.top l))
              (if (&& (Std.Bool.not (is_false l item)) (|| (at_bool l item) (== on_empty "reset")))
                (do
                  (method_if l picker "reset_prompt" [])
                  (if (at_bool l item) (method_if l picker "set_prompt" [item]))))
              0))
          ([_ "+queue" source mode target] (queue_action l picker source mode target))
          (_ (failure l "Unknown native action binding")))))
    (fn forward_action ((l L) (module_name String) (name String)) (returns Int) (errors :callback)
      (do
        (let n (A.top l))
        (reserve l (+ n 8))
        (loader_fn l module_name name)
        (let (mut i) 0)
        (while (< i n) (do (set i (+ 1 i)) (push_value l i)))
        (S.invoke l n -1)
        (- (A.top l) n)))
    (fn actions_dispatch ((l L)) (returns Int) (errors :callback)
      (do
        (reserve l 80)
        (let op (at_int l -10003))
        (match op
          (0 (actions_exports l))
          (1 (catalog_action l (A.text l -10006)))
          (2 (do (let picker (action_picker l)) (call_history l picker "append" 0) 0))
          (3 (editor_action l (A.text l -10006)))
          (4 (forward_action l "telescope._git_actions" (A.text l -10006)))
          (5 (forward_action l "telescope._entry_actions" (A.text l -10006)))
          (6 (failure l (++ "Key does not exist for 'telescope.actions': " (A.text l 2))))
          (_ (editor_callback l op)))))))
(add
  (module (foreign "C") NativeActionsBridge
    (fn run ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_actions_inner")))
  (fn ship_cb_actions_inner ((raw Int)) (returns Int)
    (match (NativePicker.actions_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :callback) -1)))
  (fn luaopen_telescope_actions ((raw Int)) (returns Int)
    (LuaApi.finish raw (NativeActionsBridge.run raw))))
