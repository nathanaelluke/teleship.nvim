; Convert Git's porcelain v1 NUL records to a lossless ASCII wire format.
(add
  (fn git_byte ((raw Std.Bytes) (i Int)) (returns Int)
    (Std.Byte.to_int (Std.Bytes.at raw i)))
  (fn git_find_zero ((raw Std.Bytes) (at Int)) (returns Int)
    (do
      (let (mut i) at)
      (while (&& (< i (Std.Bytes.len raw)) (!= (git_byte raw i) 0)) (set i (+ i 1)))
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
              (if (!= (git_byte raw (+ i 2)) 32) (set valid false)
                (do
                  (if (> i 0) (Std.String.Buf.push_str output ","))
                  (Std.String.Buf.push_str output (git_hex raw i (+ i 2)))
                  (Std.String.Buf.push_str output ":")
                  (Std.String.Buf.push_str output (git_hex raw (+ i 3) ending))
                  (Std.String.Buf.push_str output ":")
                  (let rename (|| (git_renamed (git_byte raw i)) (git_renamed (git_byte raw (+ i 1)))))
                  (set i (+ ending 1))
                  (if rename
                    (do
                      (let old_end (git_find_zero raw i))
                      (if (|| (== old_end i) (>= old_end n)) (set valid false)
                        (do
                          (Std.String.Buf.push_str output (git_hex raw i old_end))
                          (set i (+ old_end 1)))))))))))
        (if valid (++ "ok\t" (Std.String.Buf.freeze output)) "err\tinvalid git status frame"))))
  (fn git_enc ((value String)) (returns String)
    (Std.Bytes.to_hex (Std.String.to_bytes value)))
  (fn git_path_arg ((value Std.Bytes)) (returns Bool)
    (&& (> (Std.Bytes.len value) 0) (== (git_find_zero value 0) (Std.Bytes.len value))))
  (fn git_arg ((value Std.Bytes)) (returns Bool)
    (if (== (Std.Bytes.len value) 0) false
      (&& (!= (git_byte value 0) 45) (== (git_find_zero value 0) (Std.Bytes.len value)))))
  (fn git_plan ((confirm Bool) (args (Std.Array String))) (returns String)
    (++ "ok\t" (++ (if confirm "1;" "0;") (Std.String.join args (~sep ",")))))
  (fn git_switch_value ((ref String) (value String)) (returns String)
    (match (Std.String.split (Std.Bytes.to_utf8_lossy (ngram_decode ref)) (~on "/"))
      (["refs" "remotes" remote (.. branch)] (git_enc (Std.String.join branch (~sep "/"))))
      (_ value)))
  (fn git_action_reply ((op String) (selected String) (other String) (status String) (ref String)) (returns String)
    (if (&& (hex_payload selected) (&& (hex_payload other) (&& (hex_payload status) (hex_payload ref))))
      (do
        (let a (if (== op "stage") (git_path_arg (ngram_decode selected)) (git_arg (ngram_decode selected))))
        (let b (git_arg (ngram_decode other)))
        (if (Std.Bool.not a) "err\tmissing or invalid Git selection"
          (match op
            ("create" (git_plan true [(git_enc "switch") (git_enc "-c") selected]))
            ("stash" (git_plan true [(git_enc "stash") (git_enc "apply") (git_enc "--index") selected]))
            ("checkout" (git_plan false [(git_enc "checkout") selected (git_enc "--")]))
            ("switch"
              (do
                (let branch (git_switch_value ref selected))
                (if (git_arg (ngram_decode branch))
                  (git_plan false [(git_enc "switch") branch]) "err\tinvalid Git branch")))
            ("track" (git_plan false [(git_enc "checkout") (git_enc "--track") selected]))
            ("rename" (if b (git_plan false [(git_enc "branch") (git_enc "-m") selected other]) "err\tinvalid branch name"))
            ("delete" (git_plan true [(git_enc "branch") (git_enc "-D") (git_enc "--") selected]))
            ("merge" (git_plan true [(git_enc "merge") (git_enc "--") selected]))
            ("rebase" (git_plan true [(git_enc "rebase") selected]))
            ("reset_mixed" (git_plan true [(git_enc "reset") (git_enc "--mixed") selected (git_enc "--")]))
            ("reset_soft" (git_plan true [(git_enc "reset") (git_enc "--soft") selected (git_enc "--")]))
            ("reset_hard" (git_plan true [(git_enc "reset") (git_enc "--hard") selected (git_enc "--")]))
            ("checkout_file"
              (if (Std.Bool.not (git_path_arg (ngram_decode other))) "err\tmissing file"
                (git_plan true [(git_enc "checkout") selected (git_enc "--") other])))
            ("stage"
              (do
                (let flags (ngram_decode status))
                (if (< (Std.Bytes.len flags) 2) "err\tmissing Git status"
                  (if (== (git_byte flags 1) 32)
                    (git_plan false [(git_enc "restore") (git_enc "--staged") (git_enc "--") selected])
                    (git_plan false [(git_enc "add") (git_enc "--") selected])))))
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
      ("root" (git_plan false [(git_enc "rev-parse") (git_enc "--is-bare-repository") (git_enc "--show-toplevel")]))
      ("files"
        (if (&& (== arg "1") (== other "1")) "err\tGit does not support both --others and --recurse-submodules"
          (do
            (let base [(git_enc "-c") (git_enc "core.quotepath=false") (git_enc "ls-files")
                       (git_enc "-z") (git_enc "--exclude-standard") (git_enc "--cached")])
            (let extra (if (== arg "1") [(git_enc "--others")]
                       (if (== other "1") [(git_enc "--recurse-submodules")] [])))
            (git_plan false (Std.Array.append base extra)))))
      ("status"
        (git_plan false [(git_enc "status") (git_enc "--porcelain=v1") (git_enc "-z")
          (git_enc (if (== arg "1") "--untracked-files=all" "--untracked-files=normal")) (git_enc "--") (git_enc ".")]))
      ("commits" (git_plan false [(git_enc "log") (git_enc "--pretty=oneline")
        (git_enc "--abbrev-commit") (git_enc "--") (git_enc ".")]))
      ("bcommits" (if (&& (hex_payload arg) (git_path_arg (ngram_decode arg)))
        (git_plan false [(git_enc "log") (git_enc "--pretty=oneline") (git_enc "--abbrev-commit")
                        (git_enc "--follow") (git_enc "--") arg])
        "err\tNo file selected for Git history"))
      ("range"
        (if (&& (hex_payload arg) (git_path_arg (ngram_decode arg)))
          (git_plan false [(git_enc "log") (git_enc "--pretty=oneline") (git_enc "--abbrev-commit")
            (git_enc "--no-patch") (git_enc "-L") arg]) "err\tinvalid Git range"))
      ("stash" (git_plan false [(git_enc "stash") (git_enc "list")]))
      ("branches"
        (do
          (let format "--format=%(HEAD)%00%(refname)%00%(authorname)%00%(upstream:lstrip=2)%00%(committerdate:format-local:%Y/%m/%d %H:%M:%S)")
          (let base [(git_enc "for-each-ref") (git_enc format) (git_enc "--sort=-authordate") (git_enc "--")])
          (if (== other "")
            (git_plan false (Std.Array.append base
              (if (== arg "1") [(git_enc "refs/heads") (git_enc "refs/remotes")] [(git_enc "refs/heads")])))
            (if (&& (hex_payload other) (git_path_arg (ngram_decode other)))
              (git_plan false (Std.Array.append base [other])) "err\tinvalid Git branch pattern"))))
      ("original"
        (if (&& (&& (hex_payload arg) (hex_payload other))
                (&& (git_arg (ngram_decode arg)) (git_path_arg (ngram_decode other))))
          (git_plan false [(git_enc "show") (git_enc "--no-ext-diff") (git_enc "--no-textconv")
            (git_enc "--no-color") (++ arg (++ "3a" other)) (git_enc "--")])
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
          (let local_ref (Std.String.starts_with full (~prefix (git_enc "refs/heads/"))))
          (let remote_ref (Std.String.starts_with full (~prefix (git_enc "refs/remotes/"))))
          (let size (if local_ref 11 (if (&& remote remote_ref) 13 0)))
          (if (|| (== size 0) (>= (+ size 2) ref)) "-"
            (Std.String.join [(git_hex data 0 head) full (git_hex data (+ size 2) ref)
              (git_hex data (+ ref 1) author) (git_hex data (+ author 1) upstream)
              (git_hex data (+ upstream 1) n)] (~sep ":")))))))

  (fn git_picker_rows ((kind String) (remote Bool) (lines (Std.Array String))) (returns String)
    (do
      (let out (Std.String.Buf.new))
      (let (mut i) 0)
      (let (mut valid) true)
      (while (&& valid (< i (Std.Array.len lines)))
        (do
          (let line (Std.Array.at lines i))
          (if (hex_payload line)
            (do
              (let fields (match kind
                ("branches" (git_picker_branch line remote))
                ("commits" (entry_commit line))
                ("stash" (entry_stash line))
                (_ "-")))
              (Std.String.Buf.push_str out fields)
              (Std.String.Buf.push_str out ";"))
            (set valid false))
          (set i (+ i 1))))
      (if valid (++ "ok\t" (Std.String.Buf.freeze out)) "err\tinvalid git picker record")))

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
        (git_plan true (Std.Array.append [(git_enc "branch") (git_enc "-D") (git_enc "--")] refs))
        "err\tmissing or invalid Git branch")))

  (fn git_picker_reply ((fields (Std.Array String))) (returns String)
    (match fields
      (["delete" (.. refs)] (git_picker_delete refs))
      (["title" title] (git_picker_title title))
      (["keys" title] (git_picker_keys title))
      (["args" kind arg other] (git_picker_args kind arg other))
      (["rows" kind remote (.. lines)] (git_picker_rows kind (== remote "1") lines))
      (_ "err\tinvalid git picker fields"))))
