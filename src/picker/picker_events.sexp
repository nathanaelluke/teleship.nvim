; Editor callbacks hold the picker plus an epoch. A queued callback from a
; wiped prompt must never close a subsequent :find() on the same object.
(in NativePicker
  (add
    (fn picker_mouse ((l L) (start Bool)) (returns Unit)
      (do
        (let before (A.top l))
        (if start
          (do
            (api l "get_option_value") (A.push l "mousemoveevent") (A.table l 0 0)
            (if (A.call l 2 1) (A.set_field l 1 "__original_mousemoveevent") (A.pop l 1))))
        (A.get_field l 1 "__original_mousemoveevent")
        (if (== (A.type_at l -1) 1)
          (do
            (let original (at_bool l -1))
            (api l "set_option_value") (A.push l "mousemoveevent")
            (A.boolean l (|| start original)) (A.table l 0 0)
            (if (Std.Bool.not (A.call l 3 0)) (A.pop l 1))))
        (set_top l before)))
    (fn attach_events ((l L) (buf Int) (epoch Int)) (returns Unit) (errors :callback)
      (do
        (for (event ["BufLeave" "VimResized"])
          (do
            (api l "create_autocmd") (A.push l event)
            (A.table l 0 5)
            (let opts (A.top l))
            (set_number l opts "buffer" buf)
            (bool_set l opts "nested" true)
            (string_set l opts "desc" (++ "Telescope picker: " event))
            (picker_closure l (if (== event "BufLeave") 80 81) epoch)
            (A.set_field l opts "callback")
            (S.invoke l 2 1)
            (A.set_field l 1 (++ "_autocmd_" event))))))
    (fn remove_events ((l L)) (returns Unit)
      (for (event ["BufLeave" "VimResized"])
        (do
          (let name (++ "_autocmd_" event))
          (let id (int_field l 1 name))
          (if (> id 0)
            (do
              (clear l 1 name)
              (api l "del_autocmd") (push_int l id)
              (if (Std.Bool.not (A.call l 1 0)) (A.pop l 1)))))))
    (fn editor_event ((l L) (op Int)) (returns Int) (errors :callback)
      (do
        (let epoch (at_int l -10007))
        (set_top l 0)
        (push_value l -10006)
        (if (&& (== epoch (int_field l 1 "_epoch")) (Std.Bool.not (bool_field l 1 "closed")))
          (match op
            (80 (schedule_picker l 82 epoch))
            (81 (method_if l 1 "full_layout_update" []))
            (_ (if (!= (editor_id l "get_current_buf") (int_field l 1 "_owned_prompt_bufnr"))
              (do
                (bool_set l 1 "_leave_close" true)
                (let ignored (close_picker l)) ())))))
        0))))

; The original ftplugin hooks run after a window owns the buffer. Apply
; exactly these options locally, including for an extension-provided layout.
(in NativePicker
  (add
    (fn local_setting ((l L) (scope String) (id Int) (name String) (value TelescopeRpc.Value))
        (returns Unit) (errors :callback)
      (match (TelescopeScreenABI.local_option l scope id name value)
        ((error (:preview why)) (S.bad l why))
        (_ ())))
    (fn picker_filetypes ((l L)) (returns Unit) (errors :callback)
      (do
        (let prompt (int_field l 1 "prompt_win"))
        (let buf (int_field l 1 "prompt_bufnr"))
        (let results (int_field l 1 "results_win"))
        (api l "get_option_value") (A.push l "formatoptions") (A.table l 0 2)
        (set_number l (A.top l) "buf" buf) (string_set l (A.top l) "scope" "local")
        (S.invoke l 2 1)
        (let source (A.top l))
        (A.get_field l -10002 "string") (A.get_field l -1 "gsub") (erase l -2)
        (push_value l source) (A.push l "[tc]") (A.push l "") (S.invoke l 3 1)
        (let format (A.text l -1))
        (A.pop l 2)
        (local_setting l "buf" buf "formatoptions" (TelescopeRpc.Value.Str format))
        (local_setting l "buf" buf "textwidth" (TelescopeRpc.Value.Num 0))
        (local_setting l "win" prompt "wrap" (TelescopeRpc.Value.Bool false))
        (for (win [prompt results])
          (do
            (local_setting l "win" win "scrollbind" (TelescopeRpc.Value.Bool false))
            (local_setting l "win" win "signcolumn" (TelescopeRpc.Value.Str "no"))))
        (local_setting l "win" results "scrolloff" (TelescopeRpc.Value.Num 0))
        (local_setting l "win" results "foldenable" (TelescopeRpc.Value.Bool false))
        ; Like upstream, protect FileType handlers individually: a user
        ; hook can throw or close its picker while the first event runs.
        (for (area ["prompt" "results"])
          (do
            (let target (int_field l 1 (++ area "_bufnr")))
            (if (&& (Std.Bool.not (bool_field l 1 "closed")) (alive_id l "buf" target))
              (match (opt_value l target "buf" "filetype"
                       (if (== area "prompt") "TelescopePrompt" "TelescopeResults"))
                ((error :callback) (A.pop l 1))
                (_ ())))))))))

(in NativePicker
  (add
    ; Upstream initializes even a lazily installed history provider on the
    ; first close. A broken extension must not prevent window cleanup.
    (fn reset_picker_history ((l L)) (returns Unit) (errors :callback)
      (do
        (loader_fn l "telescope.actions.state" "get_current_history")
        (S.invoke l 0 1)
        (if (check_table l -1) (method_if l (A.top l) "reset" []))))))
