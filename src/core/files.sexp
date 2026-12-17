(add
  (fn command_flag ((flags String) (n Int)) (returns Bool)
    (== (Std.Byte.to_int (Std.String.raw_byte_at flags n)) 49))
  (fn file_tool ((available String)) (returns String)
    (if (command_flag available 0) "rg"
      (if (command_flag available 1) "fd"
        (if (command_flag available 2) "fdfind"
          (if (command_flag available 3) "find"
            (if (command_flag available 4) "where" ""))))))
  (fn file_args ((tool String) (flags String) (term String) (dirs (Std.Array String))) (returns String)
    (do
      (let out (Std.Array.Buf.new))
      (Std.Array.Buf.push out (git_enc tool))
      (let named (!= term ""))
      (let with_dirs (> (Std.Array.len dirs) 0))
      (match tool
        ((or "rg" "fd" "fdfind")
          (do
            (if (== tool "rg")
              (for (f ["--files" "--null" "--color=never"]) (Std.Array.Buf.push out (git_enc f)))
              (for (f ["--type" "f" "--print0" "--color" "never"]) (Std.Array.Buf.push out (git_enc f))))
            (if (command_flag flags 0) (Std.Array.Buf.push out (git_enc "--hidden")))
            (if (command_flag flags 1) (Std.Array.Buf.push out (git_enc "--no-ignore")))
            (if (command_flag flags 2) (Std.Array.Buf.push out (git_enc "--no-ignore-parent")))
            (if (command_flag flags 3) (Std.Array.Buf.push out (git_enc "-L")))
            (if (&& named (== tool "rg"))
              (do
                (Std.Array.Buf.push out (git_enc "-g"))
                (Std.Array.Buf.push out (++ "2a" (++ term "2a")))))
            (if (|| with_dirs (&& named (!= tool "rg"))) (Std.Array.Buf.push out (git_enc "--")))
            (if (&& (!= tool "rg") (|| with_dirs named))
              (Std.Array.Buf.push out (if named term (git_enc "."))))
            (for (dir dirs) (Std.Array.Buf.push out dir))))
        ("find"
          (do
            (if (command_flag flags 3) (Std.Array.Buf.push out (git_enc "-L")))
            (if with_dirs
              (for (dir dirs) (Std.Array.Buf.push out dir))
              (Std.Array.Buf.push out (git_enc ".")))
            (for (f ["-type" "f"]) (Std.Array.Buf.push out (git_enc f)))
            (if (Std.Bool.not (command_flag flags 0))
              (for (f ["-not" "-path" "*/.*"]) (Std.Array.Buf.push out (git_enc f))))
            (if named
              (do
                (Std.Array.Buf.push out (git_enc "-name"))
                (Std.Array.Buf.push out (++ "2a" (++ term "2a")))))
            (Std.Array.Buf.push out (git_enc "-print0"))))
        ("where" (for (f ["/r" "." "*"]) (Std.Array.Buf.push out (git_enc f))))
        (_ ()))
      (++ "ok\t"
        (++ (if (== tool "where") "line;" "nul;") (Std.String.join (Std.Array.Buf.freeze out) (~sep ","))))))
  (fn file_request ((flags String) (available String) (term String) (dirs (Std.Array String))) (returns String)
    (if (&& (&& (== (Std.String.raw_byte_len available) 5) (== (Std.String.raw_byte_len flags) 4))
             (&& (hex_payload term) (valid_fields dirs)))
      (do
        (let tool (file_tool available))
        (if (== tool "") "err\tInstall ripgrep, fd or find" (file_args tool flags term dirs)))
      "err\tinvalid file finder options")))
