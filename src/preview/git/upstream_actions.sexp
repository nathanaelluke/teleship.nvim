; Git actions with Telescope's own semantics: synchronous git, the same
; prompts, the same notifications, and selection.value as the operand.
(add
  (module GitUp
    (fn dep ((s Std.Foreign.C.VoidPtr) (name String) (key String)) (returns Unit)
      (errors (:preview String))
      (do
        (let module (NativeEditorPicker.require_module s name))
        (PV.get s module key)
        (NativePicker.erase s module)))
    ; string.format(fmt, ...) over stack slots; pushes the result.
    (fn format ((s Std.Foreign.C.VoidPtr) (fmt String) (args (Std.Array Int))) (returns Int)
      (errors (:preview String))
      (do
        (LuaApi.get_field s -10002 "string")
        (LuaApi.get_field s -1 "format")
        (NativePicker.erase s -2)
        (LuaApi.push s fmt)
        (for (a args) (NativePicker.push_value s a))
        (PV.call s (+ 1 (Std.Array.len args)) 1)
        (LuaApi.top s)))
    ; utils.notify(name, { msg = stack[msg], level = level })
    (fn notify ((s Std.Foreign.C.VoidPtr) (name String) (msg Int) (level String)) (returns Unit)
      (errors (:preview String))
      (do
        (let base (LuaApi.top s))
        (dep s "telescope.utils" "notify")
        (LuaApi.push s name)
        (LuaApi.table s 0 2)
        (NativePicker.push_value s msg) (LuaApi.set_field s -2 "msg")
        (LuaApi.push s level) (LuaApi.set_field s -2 "level")
        (PV.call s 2 0)
        (NativePicker.set_top s base)))
    (fn say ((s Std.Foreign.C.VoidPtr) (name String) (text String) (level String)) (returns Unit)
      (errors (:preview String))
      (do
        (LuaApi.push s text)
        (let msg (LuaApi.top s))
        (notify s name msg level)
        (NativePicker.set_top s (- msg 1))))
    (fn warn_no_selection ((s Std.Foreign.C.VoidPtr) (name String)) (returns Unit)
      (errors (:preview String))
      (say s name "Nothing currently selected" "WARN"))
    ; ask_to_confirm: vim.fn.input(prompt, default), "y"/"yes" after lower().
    (fn ask ((s Std.Foreign.C.VoidPtr) (prompt Int) (default String)) (returns Bool)
      (errors (:preview String))
      (do
        (PV.field s "fn" "input")
        (NativePicker.push_value s prompt)
        (LuaApi.push s default)
        (PV.call s 2 1)
        (let answer (Std.String.ascii_lowercase (LuaApi.text s -1)))
        (LuaApi.pop s 1)
        (|| (== answer "y") (== answer "yes"))))
    (fn state ((s Std.Foreign.C.VoidPtr) (key String)) (returns Int) (errors (:preview String))
      (do (dep s "telescope.actions.state" key) (PV.call s 0 1) (LuaApi.top s)))
    (fn picker ((s Std.Foreign.C.VoidPtr)) (returns Int) (errors (:preview String))
      (do
        (dep s "telescope.actions.state" "get_current_picker")
        (NativePicker.push_value s 1)
        (PV.call s 1 1)
        (if (Std.Bool.not (NativePicker.check_table s -1))
          (error (:preview "attempt to index a nil value")))
        (LuaApi.top s)))
    (fn close ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do (dep s "telescope.actions" "close") (NativePicker.push_value s 1) (PV.call s 1 0)))
    ; utils.get_os_command_output(argv, cwd). argv slots are Lua values,
    ; words are literal strings; cwd 0 means none. Pushes ret and the
    ; space-joined stderr, returning the exit code.
    (fn git ((s Std.Foreign.C.VoidPtr) (words (Std.Array String)) (slots (Std.Array Int)) (cwd Int))
      (returns Int) (errors (:preview String))
      (do
        (dep s "telescope.utils" "get_os_command_output")
        (LuaApi.table s (+ 1 (Std.Array.len words)) 0)
        (let argv (LuaApi.top s))
        (LuaApi.push s "git") (NativePicker.put s argv 1)
        (let (mut i) 1)
        (let (mut j) 0)
        (for (w words)
          (do
            (set i (+ i 1))
            (if (== w "%")
              (do (NativePicker.push_value s (Std.Array.at slots j)) (set j (+ j 1)))
              (LuaApi.push s w))
            (NativePicker.put s argv i)))
        (if (== cwd 0) (PV.call s 1 3)
          (do (NativePicker.push_value s cwd) (PV.call s 2 3)))
        (let stderr (LuaApi.top s))
        (let code (NativePicker.at_int s (- stderr 1)))
        (LuaApi.get_field s -10002 "table")
        (LuaApi.get_field s -1 "concat")
        (NativePicker.erase s -2)
        (NativePicker.push_value s stderr)
        (LuaApi.push s " ")
        (PV.call s 2 1)
        code))
    (fn checktime ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do (PV.vim s "cmd") (LuaApi.push s "checktime") (PV.call s 1 0)))
    (fn result ((s Std.Foreign.C.VoidPtr) (name String) (code Int) (ok String) (ok_slots (Std.Array Int))
                (bad String) (bad_slots (Std.Array Int)) (bad_level String))
      (returns Unit) (errors (:preview String))
      (do
        (let err (LuaApi.top s))
        (if (== code 0)
          (notify s name (format s ok ok_slots) "INFO")
          (do
            (let all (Std.Array.Buf.new))
            (for (slot bad_slots) (Std.Array.Buf.push all slot))
            (Std.Array.Buf.push all err)
            (notify s name (format s bad (Std.Array.Buf.freeze all)) bad_level)))))

    (fn create ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_create_branch")
        (let p (picker s))
        (PV.get s p "cwd")
        (let cwd (LuaApi.top s))
        (let branch (state s "get_current_line"))
        (if (== (LuaApi.text s branch) "")
          (say s name "Missing the new branch name" "ERROR")
          (if (Std.Bool.not (ask s (format s "Create new branch '%s'? [y/n]: " [branch]) ""))
            (notify s name (format s "branch creation canceled: '%s'" [branch]) "INFO")
            (do
              (close s)
              (let code (git s ["checkout" "-b" "%"] [branch] cwd))
              (result s name code "Switched to a new branch: %s" [branch]
                "Error when creating new branch: '%s' Git returned '%s'" [branch] "INFO"))))))

    (fn selected ((s Std.Foreign.C.VoidPtr) (name String)) (returns Int) (errors (:preview String))
      (do
        (let entry (state s "get_selected_entry"))
        (if (NativePicker.check_table s entry) entry
          (do (warn_no_selection s name) 0))))

    (fn value ((s Std.Foreign.C.VoidPtr) (entry Int) (key String)) (returns Int) (errors (:preview String))
      (do (PV.get s entry key) (LuaApi.top s)))

    (fn stash ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_apply_stash")
        (let entry (selected s name))
        (if (!= entry 0)
          (do
            (close s)
            (let v (value s entry "value"))
            (let code (git s ["stash" "apply" "--index" "%"] [v] 0))
            (result s name code "applied: '%s' " [v]
              "Error when applying: %s. Git returned: '%s'" [v] "ERROR")))))

    (fn checkout ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_checkout")
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s name))
        (if (!= entry 0)
          (do
            (close s)
            (let v (value s entry "value"))
            (let code (git s ["checkout" "%"] [v] cwd))
            (result s name code "Checked out: %s" [v]
              "Error when checking out: %s. Git returned: '%s'" [v] "ERROR")
            (if (== code 0) (checktime s))))))

    (fn switch ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_switch_branch")
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s name))
        (if (!= entry 0)
          (do
            (close s)
            (let v (value s entry "value"))
            (let ref (value s entry "refname"))
            (LuaApi.get_field s -10002 "string")
            (let lib (LuaApi.top s))
            (LuaApi.get_field s lib "match")
            (NativePicker.push_value s ref) (LuaApi.push s "^refs/remotes/%w+/")
            (PV.call s 2 1)
            (let remote (NativePicker.at_bool s -1))
            (LuaApi.pop s 1)
            (if remote
              (do
                (LuaApi.get_field s lib "gsub")
                (NativePicker.push_value s ref) (LuaApi.push s "^refs/remotes/%w+/") (LuaApi.push s "")
                (PV.call s 3 1))
              (NativePicker.push_value s v))
            (let branch (LuaApi.top s))
            (let code (git s ["switch" "%"] [branch] cwd))
            (result s name code "Switched to: '%s'" [branch]
              "Error when switching to: %s. Git returned: '%s'" [v] "ERROR")))))

    (fn rename ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_rename_branch")
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s name))
        (if (!= entry 0)
          (do
            (let v (value s entry "value"))
            (PV.field s "fn" "input")
            (LuaApi.push s "New branch name: ")
            (NativePicker.push_value s v)
            (PV.call s 2 1)
            (let fresh (LuaApi.top s))
            (if (== (LuaApi.text s fresh) "")
              (say s name "Missing the new branch name" "ERROR")
              (do
                (close s)
                (let code (git s ["branch" "-m" "%" "%"] [v fresh] cwd))
                (result s name code "Renamed branch: '%s'" [v]
                  "Error when renaming branch: %s. Git returned: '%s'" [v] "ERROR")))))))

    ; make_git_branch_action
    (fn branch_action ((s Std.Foreign.C.VoidPtr) (name String) (question String)
                       (success String) (failure String) (words (Std.Array String)))
      (returns Unit) (errors (:preview String))
      (do
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s name))
        (if (!= entry 0)
          (do
            (let v (value s entry "value"))
            (if (&& (!= question "") (Std.Bool.not (ask s (format s question [v]) "y")))
              (say s name "action canceled" "INFO")
              (do
                (close s)
                (let code (git s words [v] cwd))
                (result s name code success [v] failure [v] "ERROR")))))))

    (fn reset ((s Std.Foreign.C.VoidPtr) (mode String)) (returns Unit) (errors (:preview String))
      (do
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s "actions.git_reset_branch"))
        (if (!= entry 0)
          (do
            (let v (value s entry "value"))
            (LuaApi.push s (++ "Do you really want to " (++ mode " reset to ")))
            (NativePicker.push_value s v)
            (LuaApi.push s "? [Y/n] ")
            (LuaApi.concat s (LuaApi.c 3))
            (if (Std.Bool.not (ask s (LuaApi.top s) "y"))
              (say s "actions.git_reset_branch" "action canceled" "INFO")
              (do
                (close s)
                (let code (git s ["reset" mode "%"] [v] cwd))
                (result s "actions.git_rebase_branch" code "Reset to: '%s'" [v]
                  "Rest to: %s. Git returned: '%s'" [v] "ERROR")))))))

    (fn checkout_file ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let p (picker s))
        (let cwd (value s p "cwd"))
        (let entry (selected s "actions.git_checkout_current_buffer"))
        (if (!= entry 0)
          (do
            (close s)
            (let v (value s entry "value"))
            (let file (value s entry "current_file"))
            (let _ (git s ["checkout" "%" "--" "%"] [v file] cwd))
            (checktime s)))))

    (fn delete_one ((s Std.Foreign.C.VoidPtr)) (returns Bool) (errors (:preview String))
      (do
        (let name "actions.git_delete_branch")
        (let branch (value s 1 "value"))
        (LuaApi.get_field s -10002 "print")
        (LuaApi.push s "Deleting branch ")
        (NativePicker.push_value s branch)
        (LuaApi.concat s (LuaApi.c 2))
        (PV.call s 1 0)
        (let cwd (value s -10003 "cwd"))
        (let code (git s ["branch" "-D" "%"] [branch] cwd))
        (result s name code "Deleted branch: %s" [branch]
          "Error when deleting branch: %s. Git returned: '%s'" [branch] "ERROR")
        (== code 0)))
    (fn delete ((s Std.Foreign.C.VoidPtr)) (returns Unit) (errors (:preview String))
      (do
        (let name "actions.git_delete_branch")
        (LuaApi.push s "Do you really want to delete the selected branches? [Y/n] ")
        (if (Std.Bool.not (ask s (LuaApi.top s) "y"))
          (say s name "action canceled" "INFO")
          (do
            (let p (picker s))
            (PV.get s p "delete_selection")
            (NativePicker.push_value s p)
            (NativePicker.push_value s p)
            (PreviewClass.capture s "ship_cb_git_delete_one" 1)
            (PV.call s 2 0)))))

    (fn dispatch ((s Std.Foreign.C.VoidPtr) (name String)) (returns Bool) (errors (:preview String))
      (do
        (match name
          ("git_create_branch" (create s))
          ("git_apply_stash" (stash s))
          ("git_checkout" (checkout s))
          ("git_switch_branch" (switch s))
          ("git_rename_branch" (rename s))
          ("git_track_branch"
            (branch_action s "actions.git_track_branch" "" "Tracking branch: %s"
              "Error when tracking branch: %s. Git returned: '%s'" ["checkout" "--track" "%"]))
          ("git_delete_branch" (delete s))
          ("git_merge_branch"
            (branch_action s "actions.git_merge_branch" "Do you really want to merge branch %s? [Y/n] "
              "Merged branch: %s" "Error when merging branch: %s. Git returned: '%s'" ["merge" "%"]))
          ("git_rebase_branch"
            (branch_action s "actions.git_rebase_branch" "Do you really want to rebase branch %s? [Y/n] "
              "Rebased branch: %s" "Error when rebasing branch: %s. Git returned: '%s'" ["rebase" "%"]))
          ("git_reset_mixed" (reset s "--mixed"))
          ("git_reset_soft" (reset s "--soft"))
          ("git_reset_hard" (reset s "--hard"))
          ("git_checkout_current_buffer" (checkout_file s))
          (_ (error (:preview "unknown Git action"))))
        true)))
    (fn ship_cb_git_delete_one ((s Std.Foreign.C.VoidPtr)) (returns Int)
      (do
        (let _ (LuaApi.Raw.lua_checkstack s (LuaApi.c 80)))
        (match (GitUp.delete_one s)
          (ok (do (LuaApi.boolean s ok) 1))
          ((error (:preview reason)) (PV.failure s reason))))))
