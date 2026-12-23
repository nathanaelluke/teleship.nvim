; Layout and input are driven by Neovim's public API. The buffer attachment
; stores closures in the VM, not a raw pointer into a tracing Ship heap.
(in NativePicker
  (add
    (fn editor_id ((l L) (name String)) (returns Int) (errors :callback)
      (do
        (api l name) (S.invoke l 0 1)
        (let value (at_int l -1)) (A.pop l 1) value))
    (fn alive_id ((l L) (kind String) (id Int)) (returns Bool)
      (if (< id 1) false
        (do
          (api l (++ kind "_is_valid"))
          (push_int l id)
          (let ok (&& (A.call l 1 1) (at_bool l -1)))
          (A.pop l 1)
          ok)))
    (fn user_event ((l L) (name String)) (returns Unit) (errors :callback)
      (do
        (api l "exec_autocmds") (A.push l "User")
        (A.table l 0 2)
        (set_text l (A.top l) "pattern" name)
        (bool_set l (A.top l) "modeline" false)
        (S.invoke l 2 0)))
    (fn opt_value ((l L) (obj Int) (scope String) (name String) (value String))
        (returns Unit) (errors :callback)
      (do
        (api l "set_option_value") (A.push l name) (A.push l value)
        (A.table l 0 1) (set_number l (A.top l) scope obj)
        (S.invoke l 3 0)))
    (fn picker_buffer ((l L) (area String)) (returns Int) (errors :callback)
      (do
        (api l "create_buf") (A.boolean l false) (A.boolean l true)
        (S.invoke l 2 1)
        (let buf (at_int l -1)) (A.pop l 1)
        (set_number l 1 (++ area "_bufnr") buf)
        (set_number l 1 (++ "_owned_" (++ area "_bufnr")) buf)
        (opt_value l buf "buf" "bufhidden" "wipe")
        ; This placeholder is not the file being previewed. Only the
        ; previewer applies a filetype when it loads actual content.
        buf))
    (fn buffer_lines ((l L) (buf Int) (lines Int)) (returns Unit) (errors :callback)
      (do
        (api l "buf_set_lines") (push_int l buf) (push_int l 0) (push_int l -1)
        (A.boolean l false) (push_value l lines)
        (S.invoke l 5 0)))
    (fn move_cursor ((l L) (win Int) (line Int) (col Int)) (returns Unit) (errors :callback)
      (do
        (api l "win_set_cursor") (push_int l win) (A.table l 2 0)
        (push_int l line) (put l -2 1)
        (push_int l col) (put l -2 2)
        (S.invoke l 2 0)))
    ; Public prompt text is a literal prefix followed by the editable query.
    ; query/entry APIs receive only the editable bytes.
    (fn configure_prompt ((l L) (initial Bool)) (returns Unit) (errors :callback)
      (do
        (let buf (int_field l 1 "_owned_prompt_bufnr"))
        (let prefix (field_string l 1 "prompt_prefix"))
        (if (alive_id l "buf" buf)
          (do
            (if initial
              (do
                (api l "set_option_value") (A.push l "tabstop") (push_int l 1)
                (A.table l 0 1) (set_number l (A.top l) "buf" buf) (S.invoke l 3 0)))
            (opt_value l buf "buf" "buftype" (if (|| initial (!= prefix "")) "prompt" ""))
            (PV.field l "fn" "prompt_setprompt") (push_int l buf) (A.push l prefix)
            (S.invoke l 2 0)))))
    (fn input_line ((l L)) (returns Unit) (errors :callback)
      (do
        (let buf (int_field l 1 "_owned_prompt_bufnr"))
        (if (alive_id l "buf" buf)
          (do
            (api l "buf_get_lines") (push_int l buf) (push_int l 0) (push_int l 1)
            (A.boolean l false) (S.invoke l 4 1)
            (at l -1 1) (erase l -2)
            (let prefix (field_string l 1 "prompt_prefix"))
            (if (&& (!= prefix "") (== (A.type_at l -1) 4)
                    (Std.String.starts_with (A.text l -1) (~prefix prefix)))
              (do
                (let line (A.top l))
                (A.get_field l -10002 "string") (A.get_field l -1 "sub") (erase l -2)
                (push_value l line) (push_int l (+ 1 (Std.String.raw_byte_len prefix)))
                (S.invoke l 2 1) (erase l line))))
          (A.get_field l 1 "_prompt"))
        (if (!= (A.type_at l -1) 4) (do (A.pop l 1) (A.push l "")))))
    (fn write_prompt ((l L) (text Int)) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (let buf (int_field l 1 "_owned_prompt_bufnr"))
        (let win (int_field l 1 "prompt_win"))
        (assign l 1 "_prompt" text)
        (if (alive_id l "buf" buf)
          (do
            (A.table l 1 0)
            (let prefix (field_string l 1 "prompt_prefix"))
            (A.push l prefix) (push_value l text) (A.concat l (A.c 2)) (put l -2 1)
            (bool_set l 1 "_writing" true)
            (match (buffer_lines l buf (A.top l))
              ((error :callback) (do (bool_set l 1 "_writing" false) (error :callback)))
              (_ (bool_set l 1 "_writing" false)))
            (if (alive_id l "win" win) (move_cursor l win 1 (+ (Std.String.raw_byte_len prefix) (length l text))))))
        (set_top l before)))
    (fn remember_origin ((l L)) (returns Unit) (errors :callback)
      (do
        (set_number l 1 "original_win_id" (editor_id l "get_current_win"))
        (set_number l 1 "original_bufnr" (editor_id l "get_current_buf"))
        (set_number l 1 "original_tabpage" (editor_id l "get_current_tabpage"))
        (for (key ["cword" "cWORD" "cfile"])
          (do
            (PV.field l "fn" "expand") (A.push l (++ "<" (++ key ">")))
            (if (Std.Bool.not (A.call l 1 1)) (do (A.pop l 1) (A.push l "")))
            (A.set_field l 1 (++ "original_" key))))
        (PV.vim l "trim") (api l "get_current_line")
        (S.invoke l 0 1) (S.invoke l 1 1) (A.set_field l 1 "original_cline")))
    (fn make_layout ((l L) (resize Bool)) (returns Unit) (errors :callback (:preview String))
      (do
        (let before (A.top l))
        (let layout (if resize (S.result l 1 "layout")
          (do (let ignored (default_layout l)) (A.top l))))
        (TelescopeScreenABI.layout_method l layout (if resize "update" "mount"))
        (custom_bind l layout (~managed true))
        (set_top l before)))
    (fn install_layout ((l L) (resize Bool)) (returns Unit) (errors :callback)
      (match (custom_or_default l resize)
        ((error (:preview why)) (S.bad l why))
        ((error :callback) (error :callback))
        (_ ())))
    (fn attach_ui ((l L)) (returns Unit) (errors :callback)
      (do
        (let buf (int_field l 1 "_owned_prompt_bufnr"))
        (let epoch (int_field l 1 "_epoch"))
        (api l "buf_attach") (push_int l buf) (A.boolean l false) (A.table l 0 2)
        (picker_closure l 44 epoch) (A.set_field l -2 "on_lines")
        (picker_closure l 45 epoch) (A.set_field l -2 "on_detach")
        (S.invoke l 3 0)
        (attach_events l buf epoch)
        ; Picker mappings already run through attach_mappings. Use the
        ; global bindings for the remaining keys, as in Telescope.
        (let config (S.result l 1 "_config_defaults"))
        (loader_fn l "telescope.mappings" "apply_keymap")
        (push_int l buf) (A.get_field l 1 "attach_mappings") (S.get_field l config "mappings")
        (S.invoke l 3 0)
        (A.pop l 1)))
    ; Queue non-remappable mode transitions instead of a synchronous
    ; :startinsert!. A nil default_text leaves the prompt physically empty
    ; until Neovim enters the prompt and supplies its configured prefix.
    (fn initial_keys ((l L)) (returns Unit) (errors :callback)
      (do
        (let mode (field_string l 1 "initial_mode"))
        (if (|| (== mode "normal") (== mode "insert"))
          (do
            (PV.field l "fn" "mode") (S.invoke l 0 1)
            (let escape (if (== (A.text l -1) "n") "" "<ESC>"))
            (A.pop l 1)
            (api l "feedkeys")
            (api l "replace_termcodes")
            (A.push l (++ escape (if (== mode "normal") "A<ESC>" "A")))
            (A.boolean l true) (A.boolean l false) (A.boolean l true)
            (S.invoke l 4 1)
            (A.push l "ni") (A.boolean l true) (S.invoke l 3 0))
          (do
            (loader_fn l "telescope.utils" "notify")
            (A.push l "pickers.find")
            (A.table l 0 2)
            (set_text l (A.top l) "level" "ERROR")
            (set_text l (A.top l) "msg" (++ "`initial_mode` should be one of ['normal', 'insert'] but passed " mode))
            (S.invoke l 2 0)))))
    (fn schedule_picker ((l L) (op Int) (epoch Int)) (returns Unit) (errors :callback)
      (do
        (PV.vim l "schedule") (picker_closure l op epoch) (S.invoke l 1 0)))
    (fn maybe_queue_input ((l L) (detach_event Bool)) (returns Int) (errors :callback)
      (do
        (set_top l 0)
        (push_value l -10006)
        (let epoch (at_int l -10007))
        (if (&& (== epoch (int_field l 1 "_epoch")) (Std.Bool.not (bool_field l 1 "closed")))
          (if detach_event (schedule_picker l 47 epoch)
            (if (&& (Std.Bool.not (bool_field l 1 "_writing")) (Std.Bool.not (bool_field l 1 "_queued")))
              (do (bool_set l 1 "_queued" true) (schedule_picker l 46 epoch)))))
        0))
    (fn delete_buffer ((l L) (buf Int)) (returns Unit) (errors :callback)
      (do
        (api l "buf_delete") (push_int l buf)
        (A.table l 0 1) (bool_set l (A.top l) "force" true)
        (if (Std.Bool.not (A.call l 2 0)) (A.pop l 1))))
    (fn clean_window ((l L) (name String)) (returns Unit)
      (do
        (TelescopeScreenABI.close l (int_field l 1 (++ name "_win")))
        (let owner (++ "_owned_" name))
        (TelescopeScreenABI.close l (int_field l 1 (++ owner "_frame_win")))
        (TelescopePopup.discard l (int_field l 1 (++ owner "_frame_buf")))
        (clear l 1 (++ owner "_frame_win"))
        (clear l 1 (++ owner "_frame_buf"))
        (let buf (int_field l 1 (++ "_owned_" (++ name "_bufnr"))))
        (let external_key (++ "_external_" name))
        (let external (bool_field l 1 external_key))
        (clear l 1 external_key)
        (clear l 1 (++ owner "_bufnr"))
        (if (&& (Std.Bool.not external) (alive_id l "buf" buf))
          (delete_buffer l buf))))
    ; Only buffers allocated by this session may be removed. In particular a
    ; caller-supplied previewer can replace its window's buffer with a real file.
    (fn close_picker ((l L)) (returns Bool) (errors :callback)
      (if (bool_field l 1 "closed") false
        (do
          (let before (A.top l))
          (let ignored (next_generation l))
          (bool_set l 1 "closed" true)
          (remove_events l)
          (cancel_waiting_input l)
          (picker_mouse l false)
          (match (cache_snapshot l)
            ((error :callback) (do (assign l 1 "cache_error" (A.top l)) (set_top l before)))
            (_ ()))
          (drop_status l)
          (for (field ["finder" "sorter"])
            (match (picker_method l field (if (== field "finder") "close" "_destroy") [])
              ((error :callback) (set_top l before)) (_ ())))
          (A.get_field l 1 "all_previewers")
          (let viewers (A.top l))
          (let (mut i) 0)
          (while (&& (check_table l viewers) (< i (length l viewers)))
            (do
              (set i (+ i 1))
              (at l viewers i)
              (match (method_if l (A.top l) "teardown" []) ((error :callback) ()) (_ ()))
              (set_top l viewers)))
          (A.pop l 1)
          (match (reset_picker_history l)
            ((error :callback) ()) (_ ()))
          (set_top l before)
          (if (bool_field l 1 "_mounted")
            (do
              ; A BufLeave cleanup must preserve the destination window’s mode.
              (if (Std.Bool.not (bool_field l 1 "_leave_close"))
                (do (api l "command") (A.push l "stopinsert")
                  (if (Std.Bool.not (A.call l 1 0)) (A.pop l 1))))
              (if (bool_field l 1 "_custom_layout")
                (do
                  (A.get_field l 1 "layout")
                  (match (TelescopeScreenABI.layout_method l (A.top l) "unmount")
                    ((error _) ()) (_ ()))
                  (set_top l before))
                (for (name ["preview" "results" "prompt"]) (clean_window l name)))
              (bool_set l 1 "_mounted" false)
              (let origin (int_field l 1 "original_win_id"))
              (if (&& (Std.Bool.not (bool_field l 1 "_leave_close")) (alive_id l "win" origin))
                (do (api l "set_current_win") (push_int l origin)
                  (if (Std.Bool.not (A.call l 1 0)) (A.pop l 1))))))
          (set_top l before)
          (A.get_field l 1 "on_close")
          (if (check_callback l -1) (do (push_value l 1) (S.invoke l 1 0)) (A.pop l 1))
          true)))))

(in NativePicker
  (add
    (fn custom_area ((l L) (layout Int) (status Int) (name String) (required Bool))
        (returns Int) (errors :callback)
      (do
        (let entry (S.result l layout name))
        (let buf (field_number l entry "bufnr"))
        (let win (field_number l entry "winid"))
        ; A previewer normally replaces and wipes its initial scratch buffer.
        ; The window stays valid and must remain tracked on every resize.
        (if (&& (alive_id l "win" win)
            (|| (alive_id l "buf" buf) (&& (== name "preview") (> buf 0))))
          (do
            (set_number l 1 (++ name "_win") win)
            (set_number l 1 (++ name "_bufnr") buf)
            ; The custom layout owns cleanup; these handles are used only
            ; as stable input/output bindings, never deleted by this picker.
            (set_number l 1 (++ "_owned_" (++ name "_bufnr")) buf)
            (S.get_field l entry "border")
            ; Status records the original handles. The picker and layout
            ; expose the currently mounted windows after resizing.
            (if (> status 0)
              (do
                (set_number l status (++ name "_win") win)
                (set_number l status (++ name "_bufnr") buf)
                (if (check_table l -1)
                  (do (S.get_field l -1 "winid") (A.set_field l status (++ name "_border_win")))
                  (clear l status (++ name "_border_win")))))
            (A.set_field l 1 (++ name "_border")))
          (if required (S.bad l (++ "Invalid custom layout: missing " name))
            (do
              (if (> status 0)
                (for (suffix ["_win" "_bufnr" "_border_win"])
                  (clear l status (++ name suffix))))
              (clear l 1 (++ name "_border"))
              (clear l 1 (++ name "_win")) (clear l 1 (++ name "_bufnr")))))
        (A.pop l 1)
        win))
    (fn custom_bind ((l L) (layout Int) (?managed Bool (= false))) (returns Unit) (errors :callback)
      (do
        (bool_set l 1 "_custom_layout" (Std.Bool.not managed))
        (A.get_field l 1 "layout")
        (let same (equal l -1 layout))
        (A.pop l 1)
        (assign l 1 "layout" layout)
        (let bound (&& same (bool_field l 1 "status")))
        (if bound (A.get_field l 1 "status")
          (A.table l 0 12))
        (let status (A.top l))
        (assign l status "layout" layout)
        (assign l status "picker" 1)
        (let p (custom_area l layout status "prompt" true))
        (let r (custom_area l layout status "results" true))
        (let v (custom_area l layout (if bound 0 status) "preview" false))
        (api l "win_get_height") (push_int l r) (S.invoke l 1 1)
        (A.set_field l 1 "_results_height")
        (set_number l 1 "max_results" (int_field l 1 "__scrolling_limit"))
        (A.set_field l 1 "status")
        (session_status l)))
    (fn custom_or_default ((l L) (resize Bool)) (returns Unit) (errors :callback (:preview String))
      (do
        (let before (A.top l))
        (let config (S.result l 1 "_config_defaults"))
        (let layout (if resize
          (if (bool_field l 1 "_custom_layout")
            (do
              (let existing (S.result l 1 "layout"))
              (TelescopeScreenABI.layout_method l existing "update")
              existing)
            0)
          (TelescopeScreenABI.custom l 1 1 (if (check_table l config) config 0))))
        (if (> layout 0)
          (custom_bind l layout)
          (do
            (bool_set l 1 "_custom_layout" false)
            (make_layout l resize)))
        (set_top l before)))))
