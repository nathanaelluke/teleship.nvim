(add
  (fn command_flag ((flags String) (n Int)) (returns Bool)
    (== (Std.Byte.to_int (Std.String.raw_byte_at flags n)) 49))
  ; Ship's own search tools. They never read the ignore files of parent
  ; directories and have no --no-ignore-parent.
  (fn ship_tool ((tool String)) (returns Bool) (|| (== tool "sgrep") (== tool "sfd")))
  ; sgrep takes ripgrep's options, sfd takes fd's.
  (fn file_lister ((tool String)) (returns Bool) (|| (== tool "rg") (== tool "sgrep")))
  ; fd puts "./" before every name it ends with NUL, so read its lines.
  (fn line_output ((tool String)) (returns Bool)
    (Std.Bool.not (|| (file_lister tool) (== tool "find"))))
  (fn file_args ((tool String) (flags String) (term String) (dirs (Std.Array String))) (returns String)
    (do
      (let out (Std.Array.Buf.new))
      (Std.Array.Buf.push out (text_hex tool))
      (let named (!= term ""))
      (let with_dirs (> (Std.Array.len dirs) 0))
      (match tool
        ((or "sgrep" "sfd" "rg" "fd" "fdfind")
          (do
            (if (file_lister tool)
              (for (f ["--files" "--null" "--color=never"]) (Std.Array.Buf.push out (text_hex f)))
              (for (f ["--type" "f" "--color" "never"]) (Std.Array.Buf.push out (text_hex f))))
            (if (command_flag flags 0) (Std.Array.Buf.push out (text_hex "--hidden")))
            (if (command_flag flags 1) (Std.Array.Buf.push out (text_hex "--no-ignore")))
            (if (&& (command_flag flags 2) (Std.Bool.not (ship_tool tool))) (Std.Array.Buf.push out (text_hex "--no-ignore-parent")))
            (if (command_flag flags 3) (Std.Array.Buf.push out (text_hex "-L")))
            (if (&& named (file_lister tool))
              (do
                (Std.Array.Buf.push out (text_hex "-g"))
                (Std.Array.Buf.push out (++ "2a" (++ term "2a")))))
            (if (|| with_dirs (&& named (Std.Bool.not (file_lister tool)))) (Std.Array.Buf.push out (text_hex "--")))
            (if (&& (Std.Bool.not (file_lister tool)) (|| with_dirs named))
              (Std.Array.Buf.push out (if named term (text_hex "."))))
            (for (dir dirs) (Std.Array.Buf.push out dir))))
        ("find"
          (do
            (if (command_flag flags 3) (Std.Array.Buf.push out (text_hex "-L")))
            (if with_dirs
              (for (dir dirs) (Std.Array.Buf.push out dir))
              (Std.Array.Buf.push out (text_hex ".")))
            (for (f ["-type" "f"]) (Std.Array.Buf.push out (text_hex f)))
            (if (Std.Bool.not (command_flag flags 0))
              (for (f ["-not" "-path" "*/.*"]) (Std.Array.Buf.push out (text_hex f))))
            (if named
              (do
                (Std.Array.Buf.push out (text_hex "-name"))
                (Std.Array.Buf.push out (++ "2a" (++ term "2a")))))
            (Std.Array.Buf.push out (text_hex "-print0"))))
        ("where" (for (f ["/r" "." "*"]) (Std.Array.Buf.push out (text_hex f))))
        (_ ()))
      (++ "ok\t"
        (++ (if (line_output tool) "line;" "nul;") (Std.String.join (Std.Array.Buf.freeze out) (~sep ",")))))))
