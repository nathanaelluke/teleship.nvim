(in NativePicker
  (add
    (fn action_command ((l L) (text String)) (returns Unit) (errors :callback)
      (do (api l "command") (A.push l text) (S.invoke l 1 0)))
    (fn close_pum ((l L)) (returns Unit) (errors :callback)
      (do
        (PV.field l "fn" "pumvisible") (S.invoke l 0 1)
        (let visible (!= (at_int l -1) 0)) (A.pop l 1)
        (if visible
          (do
            (api l "feedkeys") (PV.vim l "keycode") (A.push l "<C-y>") (S.invoke l 1 1)
            (A.push l "n") (A.boolean l true) (S.invoke l 3 0)))))
    ; Closing from insert mode leaves a pending stopinsert that moves the
    ; cursor one column left. Pre-shift it like Telescope does.
    (fn close_restoring_cursor ((l L) (picker Int)) (returns Unit) (errors :callback)
      (do
        (let win (int_field l picker "original_win_id"))
        (let valid (alive_id l "win" win))
        (let (mut row) 0)
        (let (mut col) 0)
        (if valid
          (do
            (api l "win_get_cursor") (push_int l win) (S.invoke l 1 1)
            (at l -1 1) (set row (at_int l -1)) (A.pop l 1)
            (at l -1 2) (set col (at_int l -1)) (A.pop l 2)))
        (let original_mode (field_string l picker "_original_mode"))
        (close_pum l)
        (method_if l picker "close" [])
        (if (&& valid (alive_id l "win" win))
          (do
            (api l "get_mode") (S.invoke l 0 1)
            (let insert (== (field_string l (A.top l) "mode") "i"))
            (A.pop l 1)
            (if (&& insert (!= original_mode "i"))
              (do
                (api l "win_set_cursor") (push_int l win)
                (A.table l 2 0)
                (push_int l row) (put l -2 1)
                (push_int l (+ col 1)) (put l -2 2)
                (if (Std.Bool.not (A.call l 2 0)) (A.pop l 1))))))))
    (fn editor_callback ((l L) (op Int)) (returns Int) (errors :callback)
      (match op
        (7 (do (set_top l 0) (push_value l -10006) (close_action l) 0))
        (8 (put_symbol l))
        ((or 11 12 13) (hint_event l op))
        (9 (mouse_commit l))
        (10 (do
          (let success (match (A.text l -10007)
            ("delete_buffer" (remove_buffer l -10006))
            ("delete_mark" (remove_mark l))
            (_ (remove_cached l))))
          (A.boolean l success) 1))
        (_ (failure l "Unknown editor callback"))))
    (fn editor_action ((l L) (key String)) (returns Int) (errors :callback)
      (do
        (set_top l 2)
        (let picker (action_picker l))
        (match key
          ("nop" 0)
          ("close_pum" (do (close_pum l) 0))
          ((or "close" "_close") (do (close_restoring_cursor l picker) 0))
          ("center" (do (action_command l "normal! zz") 0))
          ("open_qflist" (do (action_command l "botright copen") 0))
          ("open_loclist" (do (action_command l "botright lopen") 0))
          ((or "insert_original_cword" "insert_original_cWORD" "insert_original_cfile" "insert_original_cline")
            (do
              (let source (Std.String.replace key (~from "insert_") (~to "")))
              (let value (S.result l picker source))
              (A.boolean l false)
              (if (at_bool l value) (method_if l picker "set_prompt" [value (A.top l)]))
              0))
          ("insert_value"
            (do
              (PV.vim l "schedule") (nested l 7) (push_value l 1) (finish_closure l 1) (S.invoke l 1 0)
              (global_read l "selected_entry") (S.get_field l -1 "value") 1))
          ("to_fuzzy_refine"
            (do
              (loader_fn l "telescope.actions.generate" "refine") (push_value l 1)
              (A.table l 0 1)
              (let title (field_string l picker "prompt_title"))
              (let base (match title ((or "Live Grep" "Live grep") "Find Word")
                ("LSP Dynamic Workspace Symbols" "LSP Workspace Symbols") (_ "Fuzzy over")))
              (string_set l (A.top l) "prompt_title" (++ base (++ " (" (++ (field_string l picker "_prompt") ")"))))
              (S.invoke l 2 0) 0))
          ((or "mouse_click" "double_mouse_click") (mouse_schedule l picker (== key "double_mouse_click")))
          ((or "insert_symbol" "insert_symbol_i") (insert_symbol l (== key "insert_symbol_i")))
          ((or "edit_command_line" "set_command_line" "edit_search_line" "set_search_line")
            (execute_selection l key))
          ((or "delete_mark" "delete_buffer" "remove_selected_picker") (remove_selected l picker key))
          ("complete_tag" (complete_tags l picker))
          ("which_key" (which_key l picker))
          (_ (failure l (++ "Unhandled editor action: " key))))))))

(in NativePicker
  (add
    ; utils.notify(name, { msg = text, level = severity })
    (fn native_notice ((l L) (name String) (text String) (severity String)) (returns Unit) (errors :callback)
      (do
        (PV.vim l "notify") (A.push l (++ "[telescope." (++ name (++ "]: " text))))
        (PV.field l "log" "levels")
        (A.get_field l -1 severity) (erase l -2)
        (A.table l 0 1) (A.push l "telescope.nvim") (A.set_field l -2 "title")
        (S.invoke l 3 0)))
    (fn execute_selection ((l L) (key String)) (returns Int) (errors :callback)
      (do
        (global_read l "selected_entry")
        (let entry (A.top l))
        (let value (S.result l entry "value"))
        (if (!= (A.type_at l value) 4)
          (native_notice l (++ "actions." key) "Nothing currently selected" "WARN")
          (do
            (close_action l)
            (if (== key "set_command_line")
              (do
                ; Only the explicit command-history execution action runs
                ; a user-selected command; ordinary result paths never do.
                (PV.field l "fn" "histadd") (A.push l "cmd") (push_value l value) (S.invoke l 2 0)
                (api l "command") (push_value l value) (S.invoke l 1 0))
              (do
                (api l "feedkeys")
                (A.push l (if (== key "edit_command_line") ":" "/"))
                (push_value l value)
                (if (== key "set_search_line")
                  (do (PV.vim l "keycode") (A.push l "<CR>") (S.invoke l 1 1))
                  (A.push l ""))
                (A.Raw.lua_concat l (A.c 3)) (A.push l "n") (A.boolean l true)
                (S.invoke l 3 0)))))
        0))
    (fn insert_symbol ((l L) (insert Bool)) (returns Int) (errors :callback)
      (do
        (global_read l "selected_entry")
        (S.get_field l -1 "value")
        (if (check_table l -1) (at l -1 1))
        (let value (A.top l))
        (if (== (A.type_at l value) 4)
          (do
            (close_action l)
            (PV.vim l "schedule") (nested l 8) (push_value l value) (A.boolean l insert)
            (finish_closure l 2) (S.invoke l 1 0)))
        0))
    (fn put_symbol ((l L)) (returns Int) (errors :callback)
      (do
        (if (at_bool l -10007) (action_command l "startinsert"))
        (api l "put")
        (A.table l 1 0) (push_value l -10006) (put l -2 1)
        (A.push l "") (A.boolean l true) (A.boolean l true)
        (S.invoke l 4 0)
        0))
    (fn complete_tags ((l L) (picker Int)) (returns Int) (errors :callback)
      (do
        (let sorter (S.result l picker "sorter"))
        (let tags (S.result l sorter "tags"))
        (if (Std.Bool.not (check_table l tags))
          (native_notice l "actions.complete_tag" "No tag pre-filtering set for this picker" "ERROR")
          (do
            (let delimiter (field_string l sorter "_delimiter"))
            (global_read l "current_line")
            (let query (A.text l -1))
            (let line (Std.String.trim_ascii query))
            (A.table l 0 0) (let all (A.top l))
            (A.table l 0 0) (let filtered (A.top l))
            (let (mut reopen) false)
            (A.Raw.lua_pushnil l)
            (while (advance l tags)
              (do
                (if (== (A.type_at l -2) 4)
                  (do
                    (let text (++ delimiter (++ (Std.String.to_ascii_lowercase (A.text l -2)) delimiter)))
                    (if (== line text) (set reopen true))
                    (A.push l (++ text " ")) (put l all (+ 1 (length l all)))))
                (A.pop l 1)))
            (if (Std.Bool.not reopen)
              (do
                (let (mut i) 0)
                (while (< i (length l all))
                  (do
                    (set i (+ i 1))
                    (A.get_field l -10002 "string") (A.get_field l -1 "find") (erase l -2)
                    (at l all i) (A.push l query) (S.invoke l 2 1)
                    (if (at_bool l -1)
                      (do (at l all i) (put l filtered (+ 1 (length l filtered)))))
                    (A.pop l 1)))))
            (let matches (if reopen all filtered))
            (if (== (length l matches) 0)
              (native_notice l "actions.complete_tag" "No matches found" "INFO")
              (do
                (api l "win_get_cursor") (push_int l 0) (S.invoke l 1 1)
                (at l -1 2)
                (let col (+ 1 (at_int l -1)))
                (PV.field l "fn" "complete")
                (push_int l (- col (Std.String.raw_byte_len query))) (push_value l matches)
                (S.invoke l 2 0)))))
        0))
    (fn mouse_schedule ((l L) (picker Int) (double Bool)) (returns Int) (errors :callback)
      (do
        (PV.field l "fn" "getmousepos") (S.invoke l 0 1)
        (let mouse (A.top l))
        (let target (int_field l mouse "winid"))
        (if (check_table l picker)
          (do
            (let results (== target (int_field l picker "results_win")))
            (let preview (&& (Std.Bool.not double) (== target (int_field l picker "preview_win"))))
            (if (&& (> target 0) (|| results preview))
              (do
                (PV.vim l "schedule") (nested l 9)
                (push_value l 1) (push_value l picker)
                (push_int l (if results (- (int_field l mouse "line") 1) -1))
                (A.boolean l (|| preview double))
                (finish_closure l 4) (S.invoke l 1 0)))))
        (A.push l "") 1))
    (fn mouse_commit ((l L)) (returns Int) (errors :callback)
      (do
        (push_value l -10006)
        (let picker (action_picker l))
        (if (equal l picker -10007)
          (do
            (if (>= (at_int l -10008) 0) (method_if l picker "set_selection" [-10008]))
            (if (at_bool l -10009)
              (do
                (loader_fn l "telescope.actions" "select_default") (push_value l 1)
                (S.invoke l 1 0)))))
        0))
    (fn remove_mark ((l L)) (returns Bool) (errors :callback)
      (do
        (A.get_field l -10002 "string") (A.get_field l -1 "match") (erase l -2)
        (S.get_field l 1 "ordinal") (A.push l "^'?(.)") (S.invoke l 2 1)
        (let mark (A.top l))
        (if (!= (A.type_at l mark) 4) false
          (do
            (let key (A.text l mark))
            (if (!= key (Std.String.to_ascii_lowercase key))
              (do (api l "del_mark") (push_value l mark) (A.call l 1 0))
              (do
                (let buf (field_number l 1 "bufnr"))
                (let handle (if (alive_id l "buf" buf) buf
                  (do
                    (PV.field l "fn" "bufnr") (S.get_field l 1 "filename")
                    (S.invoke l 1 1) (at_int l -1))))
                (if (Std.Bool.not (alive_id l "buf" handle)) false
                  (do (api l "buf_del_mark") (push_int l handle) (push_value l mark) (A.call l 2 0)))))))))
    (fn remove_cached ((l L)) (returns Bool) (errors :callback)
      (do
        (global_read l "cached_pickers")
        (let cache (A.top l))
        (let item (S.result l 1 "value"))
        (let (mut found) false)
        (let (mut i) 0)
        (while (&& (check_table l cache) (Std.Bool.not found) (< i (length l cache)))
          (do
            (set i (+ i 1)) (at l cache i)
            (S.get_field l -1 "value")
            (set found (|| (equal l item -2) (equal l item -1)))
            (A.pop l 2)))
        (if found
          (do
            (A.get_field l -10002 "table") (A.get_field l -1 "remove") (erase l -2)
            (push_value l cache) (push_int l i) (S.invoke l 2 0)))
        found))
    (fn remove_buffer ((l L) (picker Int)) (returns Bool) (errors :callback)
      (do
        (let buf (field_number l 1 "bufnr"))
        (if (Std.Bool.not (alive_id l "buf" buf)) false
          (do
            (api l "get_option_value") (A.push l "buftype") (A.table l 0 1)
            (set_number l (A.top l) "buf" buf) (S.invoke l 2 1)
            (let term (== (A.text l -1) "terminal"))
            (api l "buf_delete") (push_int l buf) (A.table l 0 1)
            (bool_set l (A.top l) "force" term)
            (let ok (A.call l 2 0))
            (if (&& ok (== (int_field l picker "original_bufnr") buf))
              (do
                (let win (int_field l picker "original_win_id"))
                (if (alive_id l "win" win)
                  (do
                    (PV.field l "fn" "getjumplist") (push_int l win) (S.invoke l 1 1)
                    (at l -1 1)
                    (let jumps (A.top l))
                    (let (mut i) (length l jumps))
                    (let (mut candidate) 0)
                    (while (&& (> i 0) (== candidate 0))
                      (do
                        (at l jumps i) (let handle (field_number l (A.top l) "bufnr"))
                        (if (&& (> handle 0) (!= handle buf))
                          (do
                            (api l "buf_is_loaded") (push_int l handle)
                            (if (&& (A.call l 1 1) (at_bool l -1)) (set candidate handle))
                            (A.pop l 1)))
                        (A.pop l 1)
                        (set i (- i 1))))
                    (if (== candidate 0)
                      (do
                        (api l "create_buf") (A.boolean l true) (A.boolean l true)
                        (S.invoke l 2 1) (set candidate (at_int l -1))))
                    (api l "win_set_buf") (push_int l win) (push_int l candidate) (S.invoke l 2 0)
                    (set_number l picker "original_bufnr" candidate))
                  (do
                    (PV.field l "fn" "win_getid")
                    (push_int l 1) (A.get_field l picker "original_tabpage") (S.invoke l 2 1)
                    (let fresh (at_int l -1))
                    (if (alive_id l "win" fresh)
                      (do
                        (set_number l picker "original_win_id" fresh)
                        (api l "win_get_buf") (push_int l fresh) (S.invoke l 1 1)
                        (A.set_field l picker "original_bufnr")))))))
            ok))))
    (fn remove_selected ((l L) (picker Int) (key String)) (returns Int) (errors :callback)
      (do
        (nested l 10) (push_value l picker) (A.push l key) (finish_closure l 2)
        (method_if l picker "delete_selection" [(A.top l)])
        (if (== key "remove_selected_picker")
          (do
            (global_read l "cached_pickers")
            (if (&& (check_table l -1) (== (length l -1) 0)) (close_action l))))
        0))))
