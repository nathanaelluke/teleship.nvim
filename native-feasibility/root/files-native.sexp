; Pure Ship file-picker domain slice. No Neovim Lua host or external
; implementation shim: file acquisition, byte framing and ranking are native.
(add
  (module TelescopeNativeFiles
    (type Result (record (.count Int) (.entries (Std.Array Std.Bytes)) (.order String)))

    (fn owned ((slice Std.Bytes.Slice)) (returns Std.Bytes)
      (do
        (let out (Std.Bytes.Buf.new (~capacity (Std.Bytes.len slice))))
        (Std.Bytes.Buf.push out slice)
        (Std.Bytes.Buf.freeze out)))

    (fn split_files ((raw Std.Bytes) (separator Int)) (returns (Std.Array Std.Bytes))
      (do
        (let out (Std.Array.Buf.new))
        (let length (Std.Bytes.len raw))
        (let (mut begin) 0)
        (let (mut i) 0)
        (while (< i length)
          (do
            (if (== (git_byte raw i) separator)
              (do
                (if (> i begin)
                  (Std.Array.Buf.push out
                    (owned (Std.Bytes.Slice.take (Std.Bytes.Slice.drop raw (~count begin)) (~count (- i begin))))))
                (set begin (+ i 1))))
            (set i (+ i 1))))
        (if (< begin length)
          (Std.Array.Buf.push out (owned (Std.Bytes.Slice.drop raw (~count begin)))))
        (Std.Array.Buf.freeze out)))

    (fn rank_paths ((paths (Std.Array Std.Bytes)) (prompt String) (limit Int) (?style_file Bool (= true))) (returns String)
      (do
        (let count (if (< limit 1) 1 (if (> limit 4096) 4096 limit)))
        (let state (Ranking .id "native-files" .query (Std.String.to_bytes prompt) .gram 2
          .sep 47 .file style_file .limit count .next 0 .items (Std.Array.Buf.new (~capacity count))
          .pending (Std.Bytes.Buf.new)))
        (for (item paths) (rank_record state item))
        (rank_finish state)))

    (fn command_for ((tool String) (cwd String) (flags String) (name String) (dirs (Std.Array String)))
      (returns (tuple Std.Process.Command Int))
      (do
        (let plan (file_args tool flags (git_enc name) dirs))
        (let parsed (Std.String.split plan (~on ";")))
        (let written (Std.String.split (Std.Array.at parsed 1) (~on ",")))
        (let argv (Std.Array.Buf.new))
        (let (mut i) 1)
        (while (< i (Std.Array.len written))
          (do
            (match (Std.Bytes.to_utf8 (ngram_decode (Std.Array.at written i)))
              ((Std.Option.Some arg) (Std.Array.Buf.push argv arg))
              (_ ()))
            (set i (+ i 1))))
        (tuple
          (Std.Process.command tool (~args (Std.Array.Buf.freeze argv)) (~cwd (Std.Option.Some cwd)))
          (if (== tool "where") 10 0))))

    (fn acquire ((cwd String) (flags String) (term String) (dirs (Std.Array String)))
      (returns (Std.Array Std.Bytes))
      (effects Std.Process.Service Std.Reactor.Service)
      (errors (:file_source String))
      (do
        (let (mut entries) (Std.Array.empty))
        (let (mut done) false)
        (for (tool ["rg" "fd" "fdfind" "find" "where"])
          (if (Std.Bool.not done)
            (do
              (let (tuple command separator) (command_for tool cwd flags term dirs))
              (match (Std.Process.output command)
                (response
                  (match (.status response)
                    ((Std.Process.ExitStatus.Exited 0)
                      (do (set entries (split_files (.stdout response) separator)) (set done true)))
                    (_ (error (:file_source (++ tool " did not complete successfully"))))))
                ((error (:not_found _)) ())
                ((error (:permission_denied msg)) (error (:file_source msg)))
                ((error (:io_error msg)) (error (:file_source msg)))))))
        (if done entries (error (:file_source "Install ripgrep, fd, or find")))))

    (fn search ((cwd String) (prompt String) (flags String) (term String) (dirs (Std.Array String)) (limit Int))
      (returns Result)
      (effects Std.Process.Service Std.Reactor.Service)
      (errors (:file_source String))
      (do
        (let entries (acquire cwd flags term dirs))
        (Result .count (Std.Array.len entries) .entries entries .order (rank_paths entries prompt limit)))))

  (fn (program) pure_files ((args (Std.Array String))) (returns Std.Exit)
    (if (< (Std.Array.len args) 2)
      (do (Std.Console.Service.eprint "usage: pure-files DIRECTORY QUERY [HIDDEN]") (Std.Exit.Failure 2))
      (do
        (let cwd (Std.Array.at args 0))
        (let prompt (Std.Array.at args 1))
        (let hidden (&& (> (Std.Array.len args) 2) (== (Std.Array.at args 2) "1")))
        (match (TelescopeNativeFiles.search cwd prompt (if hidden "1000" "0000") "" (Std.Array.empty) 250)
          (result
            (do
              (Std.Console.Service.print (.order result))
              (for (entry (.entries result)) (Std.Console.Service.print (Std.Bytes.to_hex entry)))
              Std.Exit.Success))
          ((error (:file_source msg)) (do (Std.Console.Service.eprint msg) (Std.Exit.Failure 1))))))))
