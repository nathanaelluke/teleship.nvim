; Ripgrep option and result policy in Ship. Paths and text remain bytes
; through selection; JSON is decoded by the same Ship parser as the oracle.
(add
  (module TelescopeNativeGrep
    (type Hit (record (.path Std.Bytes) (.text Std.Bytes) (.line Int) (.column Int)))
    (fn decode ((raw_event Std.Bytes)) (returns (Std.Option Hit))
      (match (Std.String.split (rg_parse raw_event) (~on ":"))
        ([filename row col body]
          (Std.Option.Some (Hit .path (ngram_decode filename) .text (ngram_decode body)
            .line (worker_int row) .column (worker_int col))))
        (_ Std.Option.None)))
    (fn hits ((stdout Std.Bytes)) (returns (Std.Array Hit))
      (do
        (let parsed (Std.Array.Buf.new))
        (for (raw_event (TelescopeNativeFiles.split_files stdout 10))
          (match (decode raw_event)
            ((Std.Option.Some hit) (Std.Array.Buf.push parsed hit))
            (_ ())))
        (Std.Array.Buf.freeze parsed)))
    (fn args ((pattern String) (?fixed Bool (= false)) (?hidden Bool (= false)) (?extra (Std.Array String) (= (Std.Array.empty))))
      (returns (Std.Array String))
      (do
        (let result (Std.Array.Buf.new))
        (for (part ["rg" "--json" "--color=never" "--smart-case"]) (Std.Array.Buf.push result part))
        (if fixed (Std.Array.Buf.push result "--fixed-strings"))
        (if hidden (Std.Array.Buf.push result "--hidden"))
        (for (part extra) (Std.Array.Buf.push result part))
        (Std.Array.Buf.push result "--")
        (Std.Array.Buf.push result pattern)
        (Std.Array.Buf.freeze result)))
    (fn title_word ((needle String)) (returns String)
      (Std.String.join (Std.String.split needle (~on "\n")) (~sep "\\n")))
    (fn search ((cwd String) (pattern String) (?fixed Bool (= false)) (?hidden Bool (= false)))
      (returns (Std.Array Hit))
      (effects Std.Process.Service Std.Reactor.Service)
      (errors (:grep_source String))
      (do
        (let argv (args pattern ~fixed ~hidden))
        (let options (Std.Array.Buf.new))
        (let (mut i) 1)
        (while (< i (Std.Array.len argv))
          (do (Std.Array.Buf.push options (Std.Array.at argv i)) (set i (+ i 1))))
        (match (Std.Process.output (Std.Process.command "rg" (~args (Std.Array.Buf.freeze options)) (~cwd (Std.Option.Some cwd))))
          (out (match (.status out)
                 ((Std.Process.ExitStatus.Exited 0) (hits (.stdout out)))
                 ((Std.Process.ExitStatus.Exited 1) (Std.Array.empty))
                 (_ (error (:grep_source (Std.Bytes.to_utf8_lossy (.stderr out)))))))
          ((error (:not_found msg)) (error (:grep_source msg)))
          ((error (:permission_denied msg)) (error (:grep_source msg)))
          ((error (:io_error msg)) (error (:grep_source msg))))))))

; Public picker output contracts. A program supplied in vimgrep_arguments
; is an argv array, not a command line. Only the stock rg vector opts into
; JSON automatically, to retain unambiguous filenames and byte positions.
(in TelescopeNativeGrep
  (add
    (type Format
      (record (.json Bool) (.files Bool) (.invert Bool) (.line_only Bool)
              (.nul Bool) (.literal Bool) (.add_json Bool)))

    ; JSON events retain the original line, not --replace or -o output.
    ; Do not mistake the "o" in -gfoo or a replacement for an option.
    (fn plain_switch ((arg String)) (returns Bool)
      (do
        (let raw (Std.String.to_bytes arg))
        (let size (Std.Bytes.len raw))
        (let (mut plain) (Std.String.starts_with arg (~prefix "--replace=")))
        (let (mut i) 1)
        (if (&& (== (entry_chr raw 0) 45) (!= (entry_chr raw 1) 45))
          (while (< i size)
            (do
              (match (entry_chr raw i)
                ((or 111 114 99 73 78 112) (do (set plain true) (set i size)))
                ((or 61 103 102 109 101 116 84 65 66 67 69 77 106) (set i size))
                (_ ()))
              (set i (+ i 1)))))
        plain))
    (fn inspect ((argv (Std.Array String)) (base_size Int) (blank Bool))
      (returns Format)
      (do
        (let stock ["rg" "--color=never" "--no-heading" "--with-filename" "--line-number" "--column" "--smart-case"])
        (let (mut standard) (== base_size (Std.Array.len stock)))
        (let (mut json) false)
        (let (mut files) false)
        (let (mut invert) blank)
        (let (mut nul) false)
        (let (mut column) false)
        (let (mut line) false)
        (let (mut literal) false)
        (let (mut i) 0)
        (let (mut skip) false)
        (let (mut grep) false)
        (for (flag argv)
          (do
            (if (&& standard (< i base_size) (!= (Std.Array.at stock i) flag))
              (set standard false))
            (if (== i 0)
              (do
                (let named (Std.String.split flag (~on "/")))
                (let name (Std.Array.at named (- (Std.Array.len named) 1)))
                (set grep (|| (== name "grep") (== name "ggrep") (== name "egrep") (== name "fgrep"))))
              (if skip (set skip false)
                (do
                  (let short (grep_short_flags (Std.String.to_bytes flag)))
                  (if (plain_switch flag) (set standard false))
                  (if (|| (== short 1) (== short 3) (== flag "--invert-match")) (set invert true))
                  (if (|| (>= short 2) (== flag "--files-with-matches") (== flag "--files-without-match")
                          (&& grep (== flag "-L"))) (set files true))
                  (match flag
                    ("--json" (set json true))
                    ("--no-json" (do (set json false) (set standard false)))
                    ((or "-0" "--null" "-Z") (set nul true))
                    ((or "--only-matching" "-o" "--heading" "--no-filename" "--count" "--vimgrep")
                      (do (set standard false) (if (== flag "--vimgrep") (set column true))))
                    ((or "--replace" "-r") (do (set standard false) (set skip true)))
                    ("--column" (set column true))
                    ("--no-column" (do (set column false) (set standard false)))
                    ((or "--line-number" "-n") (set line true))
                    ((or "--fixed-strings" "-F") (set literal true))
                    ((or "-g" "--glob" "-f" "-m" "-e" "-t" "-T" "--type" "--type-not"
                         "--encoding" "--iglob" "--max-count" "--regexp" "--file") (set skip true))
                    (_ ())))))
            (set i (+ i 1))))
        (let add_json (&& standard (Std.Bool.not (|| files invert json))))
        (let structured (&& (Std.Bool.not files) (|| json add_json)))
        (Format .json structured .files files .invert invert
          .line_only (|| invert (&& (Std.Bool.not structured) (Std.Bool.not column) (|| grep line)))
          .nul (&& files nul) .literal literal .add_json add_json)))

    ; Same escaping as grep_string's regex-compatible literal search. No
    ; shell escaping: both the pattern and all path arguments stay separate.
    (fn literal_pattern ((value String)) (returns String)
      (do
        (let raw (Std.String.to_bytes value))
        (let out (Std.Bytes.Buf.new))
        (let (mut i) 0)
        (while (< i (Std.Bytes.len raw))
          (do
            (let ch (Std.Bytes.at raw i))
            (match (Std.Byte.to_int ch)
              ((or 92 45 40 41 91 93 123 125 63 43 42 94 36 46 124)
                (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 92)))
              (_ ()))
            (Std.Bytes.Buf.push_byte out ch)
            (set i (+ 1 i))))
        (Std.Bytes.to_utf8_unchecked (Std.Bytes.Buf.freeze out))))))
