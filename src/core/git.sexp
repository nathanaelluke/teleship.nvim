; Convert Git's porcelain v1 NUL records to a lossless ASCII wire format.
(add
  (fn git_find_zero ((raw Std.Bytes) (at Int)) (returns Int)
    (do
      (let (mut i) at)
      (while (&& (< i (Std.Bytes.len raw)) (!= (byte_at raw i) 0)) (set i (+ i 1)))
      i))
  (fn git_hex ((raw Std.Bytes) (start Int) (end Int)) (returns String)
    (Std.Bytes.to_hex (Std.Bytes.Slice.take (Std.Bytes.Slice.drop raw (~count start)) (~count (- end start)))))
  (fn git_renamed ((code Int)) (returns Bool) (|| (== code 82) (== code 67)))
  (fn git_range_reply ((first String) (last String) (file String)) (returns String)
    (match [(Std.String.to_int first) (Std.String.to_int last)]
      ([(Std.Option.Some a) (Std.Option.Some b)]
        (if (|| (< a 1) (< b 1)) "err\tinvalid Git line range"
          (do
            (let lo (if (< a b) a b))
            (let hi (if (< a b) b a))
            (++ "ok\t" (++ (Std.Int.to_string lo) (++ "," (++ (Std.Int.to_string hi) (++ ":" file))))))))
      (_ "err\tinvalid Git line range")))
  (fn git_status_reply ((hex String)) (returns String)
    (if (Std.Bool.not (hex_payload hex)) "err\tinvalid git data"
      (do
        (let raw (ngram_decode hex))
        (let n (Std.Bytes.len raw))
        (let output (Std.String.Buf.new))
        (let (mut i) 0)
        (let (mut valid) true)
        (while (&& valid (< i n))
          (do
            (let ending (git_find_zero raw i))
            (if (|| (>= ending n) (< (- ending i) 4)) (set valid false)
              (if (!= (byte_at raw (+ i 2)) 32) (set valid false)
                (do
                  (if (> i 0) (Std.String.Buf.push_str output ","))
                  (Std.String.Buf.push_str output (git_hex raw i (+ i 2)))
                  (Std.String.Buf.push_str output ":")
                  (Std.String.Buf.push_str output (git_hex raw (+ i 3) ending))
                  (Std.String.Buf.push_str output ":")
                  (let rename (|| (git_renamed (byte_at raw i)) (git_renamed (byte_at raw (+ i 1)))))
                  (set i (+ ending 1))
                  (if rename
                    (do
                      (let old_end (git_find_zero raw i))
                      (if (|| (== old_end i) (>= old_end n)) (set valid false)
                        (do
                          (Std.String.Buf.push_str output (git_hex raw i old_end))
                          (set i (+ old_end 1)))))))))))
        (if valid (++ "ok\t" (Std.String.Buf.freeze output)) "err\tinvalid git status frame"))))
  (fn git_path_arg ((value Std.Bytes)) (returns Bool)
    (&& (> (Std.Bytes.len value) 0) (== (git_find_zero value 0) (Std.Bytes.len value))))
  (fn git_arg ((value Std.Bytes)) (returns Bool)
    (if (== (Std.Bytes.len value) 0) false
      (&& (!= (byte_at value 0) 45) (== (git_find_zero value 0) (Std.Bytes.len value)))))
  (fn git_plan ((confirm Bool) (args (Std.Array String))) (returns String)
    (++ "ok\t" (++ (if confirm "1;" "0;") (Std.String.join args (~sep ",")))))
  (fn git_switch_value ((ref String) (value String)) (returns String)
    (match (Std.String.split (Std.Bytes.to_utf8_lossy (ngram_decode ref)) (~on "/"))
      (["refs" "remotes" remote (.. branch)] (text_hex (Std.String.join branch (~sep "/"))))
      (_ value)))
  (fn git_action_reply ((op String) (selected String) (other String) (status String) (ref String)) (returns String)
    (if (&& (hex_payload selected) (&& (hex_payload other) (&& (hex_payload status) (hex_payload ref))))
      (do
        (let a (if (== op "stage") (git_path_arg (ngram_decode selected)) (git_arg (ngram_decode selected))))
        (let b (git_arg (ngram_decode other)))
        (if (Std.Bool.not a) "err\tmissing or invalid Git selection"
          (match op
            ("create" (git_plan true [(text_hex "switch") (text_hex "-c") selected]))
            ("stash" (git_plan true [(text_hex "stash") (text_hex "apply") (text_hex "--index") selected]))
            ("checkout" (git_plan false [(text_hex "checkout") selected (text_hex "--")]))
            ("switch"
              (do
                (let branch (git_switch_value ref selected))
                (if (git_arg (ngram_decode branch))
                  (git_plan false [(text_hex "switch") branch]) "err\tinvalid Git branch")))
            ("track" (git_plan false [(text_hex "checkout") (text_hex "--track") selected]))
            ("rename" (if b (git_plan false [(text_hex "branch") (text_hex "-m") selected other]) "err\tinvalid branch name"))
            ("delete" (git_plan true [(text_hex "branch") (text_hex "-D") (text_hex "--") selected]))
            ("merge" (git_plan true [(text_hex "merge") (text_hex "--") selected]))
            ("rebase" (git_plan true [(text_hex "rebase") selected]))
            ("reset_mixed" (git_plan true [(text_hex "reset") (text_hex "--mixed") selected (text_hex "--")]))
            ("reset_soft" (git_plan true [(text_hex "reset") (text_hex "--soft") selected (text_hex "--")]))
            ("reset_hard" (git_plan true [(text_hex "reset") (text_hex "--hard") selected (text_hex "--")]))
            ("checkout_file"
              (if (Std.Bool.not (git_path_arg (ngram_decode other))) "err\tmissing file"
                (git_plan true [(text_hex "checkout") selected (text_hex "--") other])))
            ("stage"
              (do
                (let flags (ngram_decode status))
                (if (< (Std.Bytes.len flags) 2) "err\tmissing Git status"
                  (if (== (byte_at flags 1) 32)
                    (git_plan false [(text_hex "restore") (text_hex "--staged") (text_hex "--") selected])
                    (git_plan false [(text_hex "add") (text_hex "--") selected])))))
            (_ "err\tunknown Git action"))))
      "err\tinvalid Git action fields")))

; The host supplies Git's process output and runs editor callbacks. Select
; default actions, argv and row interpretation here, not in key handlers.
(add
  (fn git_picker_title ((title String)) (returns String)
    (match title
      ("Git files" "ok\tGit Files")
      ("Git status" "ok\tGit Status")
      ("Git branches" "ok\tGit Branches")
      ("Git commits" "ok\tGit Commits")
      ("Git stash" "ok\tGit Stash")
      ("Buffer commits" "ok\tGit BCommits")
      ("Git commits in range" "ok\tGit BCommits in range")
      (_ "err\tunknown Git picker")))

  (fn git_picker_keys ((title String)) (returns String)
    (match title
      ("Git status" "ok\t-:<Tab>:git_staging_toggle")
      ("Git branches"
        "ok\tselect:<CR>:git_checkout;-:<C-t>:git_track_branch;-:<C-r>:git_rebase_branch;-:<C-a>:git_create_branch;-:<C-s>:git_switch_branch;-:<C-d>:git_delete_branch;-:<C-y>:git_merge_branch")
      ("Git commits"
        "ok\tselect:<CR>:git_checkout;-:<C-r>m:git_reset_mixed;-:<C-r>s:git_reset_soft;-:<C-r>h:git_reset_hard")
      ("Git stash" "ok\tselect:<CR>:git_apply_stash")
      (_ (if (|| (== title "Buffer commits") (== title "Git commits in range"))
        "ok\tselect:<CR>:git_checkout_current_buffer;split:<C-x>:diff_horizontal;vsplit:<C-v>:diff_vertical;tab:<C-t>:diff_tab"
        "err\tunknown Git picker"))))

  (fn git_picker_args ((kind String) (arg String) (other String)) (returns String)
    (match kind
      ("root" (git_plan false [(text_hex "rev-parse") (text_hex "--is-bare-repository") (text_hex "--show-toplevel")]))
      ("files"
        (if (&& (== arg "1") (== other "1")) "err\tGit does not support both --others and --recurse-submodules"
          (do
            (let base [(text_hex "-c") (text_hex "core.quotepath=false") (text_hex "ls-files")
                       (text_hex "-z") (text_hex "--exclude-standard") (text_hex "--cached")])
            (let extra (if (== arg "1") [(text_hex "--others")]
                       (if (== other "1") [(text_hex "--recurse-submodules")] [])))
            (git_plan false (Std.Array.append base extra)))))
      ("status"
        (git_plan false [(text_hex "status") (text_hex "--porcelain=v1") (text_hex "-z")
          (text_hex (if (== arg "1") "--untracked-files=all" "--untracked-files=normal")) (text_hex "--") (text_hex ".")]))
      ("commits" (git_plan false [(text_hex "log") (text_hex "--pretty=oneline")
        (text_hex "--abbrev-commit") (text_hex "--") (text_hex ".")]))
      ("bcommits" (if (&& (hex_payload arg) (git_path_arg (ngram_decode arg)))
        (git_plan false [(text_hex "log") (text_hex "--pretty=oneline") (text_hex "--abbrev-commit")
                        (text_hex "--follow") (text_hex "--") arg])
        "err\tNo file selected for Git history"))
      ("range"
        (if (&& (hex_payload arg) (git_path_arg (ngram_decode arg)))
          (git_plan false [(text_hex "log") (text_hex "--pretty=oneline") (text_hex "--abbrev-commit")
            (text_hex "--no-patch") (text_hex "-L") arg]) "err\tinvalid Git range"))
      ("stash" (git_plan false [(text_hex "stash") (text_hex "list")]))
      ("branches"
        (do
          (let format "--format=%(HEAD)%00%(refname)%00%(authorname)%00%(upstream:lstrip=2)%00%(committerdate:format-local:%Y/%m/%d %H:%M:%S)")
          (let base [(text_hex "for-each-ref") (text_hex format) (text_hex "--sort=-authordate") (text_hex "--")])
          (if (== other "")
            (git_plan false (Std.Array.append base
              (if (== arg "1") [(text_hex "refs/heads") (text_hex "refs/remotes")] [(text_hex "refs/heads")])))
            (if (&& (hex_payload other) (git_path_arg (ngram_decode other)))
              (git_plan false (Std.Array.append base [other])) "err\tinvalid Git branch pattern"))))
      ("original"
        (if (&& (&& (hex_payload arg) (hex_payload other))
                (&& (git_arg (ngram_decode arg)) (git_path_arg (ngram_decode other))))
          (git_plan false [(text_hex "show") (text_hex "--no-color") (++ arg (++ "3a" other)) (text_hex "--")])
          "err\tinvalid file revision"))
      (_ "err\tinvalid git picker command")))

  ; NULs delimit fields, not shell-quoted text. Branch and author names
  ; containing pipes, apostrophes and backslashes survive the round trip.
  (fn git_picker_branch ((line String) (remote Bool)) (returns String)
    (do
      (let data (ngram_decode line))
      (let n (Std.Bytes.len data))
      (let head (git_find_zero data 0))
      (let ref (git_find_zero data (+ head 1)))
      (let author (git_find_zero data (+ ref 1)))
      (let upstream (git_find_zero data (+ author 1)))
      (if (|| (!= head 1) (>= upstream n)) "-"
        (do
          (let full (git_hex data (+ head 1) ref))
          (let local_ref (Std.String.starts_with full (~prefix (text_hex "refs/heads/"))))
          (let remote_ref (Std.String.starts_with full (~prefix (text_hex "refs/remotes/"))))
          (let size (if local_ref 11 (if (&& remote remote_ref) 13 0)))
          (if (|| (== size 0) (>= (+ size 2) ref)) "-"
            (Std.String.join [(git_hex data 0 head) full (git_hex data (+ size 2) ref)
              (git_hex data (+ ref 1) author) (git_hex data (+ author 1) upstream)
              (git_hex data (+ upstream 1) n)] (~sep ":")))))))

  (fn git_picker_delete ((refs (Std.Array String))) (returns String)
    (do
      (let (mut valid) (> (Std.Array.len refs) 0))
      (let (mut i) 0)
      (while (&& valid (< i (Std.Array.len refs)))
        (do
          (let name (Std.Array.at refs i))
          (set valid (&& (hex_payload name) (git_arg (ngram_decode name))))
          (set i (+ i 1))))
      (if valid
        (git_plan true (Std.Array.append [(text_hex "branch") (text_hex "-D") (text_hex "--")] refs))
        "err\tmissing or invalid Git branch"))))
