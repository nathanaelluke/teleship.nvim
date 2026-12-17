; Ripgrep option and result policy in Ship. Paths and text remain bytes
; through selection; JSON is decoded by the same Ship parser as the oracle.
(add
  (module TelescopeNativeGrep
    (type Hit (record (.path Std.Bytes) (.text Std.Bytes) (.line Int) (.column Int)))
    ; ripgrep writes each JSON event with a fixed key order. A match event in
    ; that exact shape, with text (not base64) fields, is read here in one
    ; pass. Any other shape returns None and goes through the full parser,
    ; so both paths give the same Hit for every input.
    (type Scan (record (.raw Std.Bytes) (.at (mut Int)) (.ok (mut Bool))))
    (fn scan_byte ((c Scan) (i Int)) (returns Int)
      (if (< i (Std.Bytes.len (.raw c))) (Std.Byte.to_int (Std.Bytes.at (.raw c) i)) -1))
    (fn scan_lit ((c Scan) (lit Std.Bytes)) (returns Unit)
      (if (.ok c)
        (do
          (let n (Std.Bytes.len lit))
          (let at (.at c))
          (let (mut i) 0)
          (while (&& (< i n) (== (scan_byte c (+ at i)) (Std.Byte.to_int (Std.Bytes.at lit i))))
            (set i (+ i 1)))
          (if (== i n) (set (.at c) (+ at n)) (set (.ok c) false)))))
    (fn scan_int ((c Scan)) (returns Int)
      (do
        (let (mut n) 0)
        (let (mut digits) 0)
        (while (&& (.ok c) (>= (scan_byte c (.at c)) 48) (<= (scan_byte c (.at c)) 57))
          (do
            (set n (+ (* n 10) (- (scan_byte c (.at c)) 48)))
            (set digits (+ digits 1))
            (if (> digits 15) (set (.ok c) false))
            (set (.at c) (+ (.at c) 1))))
        (if (|| (== digits 0) (&& (> digits 1) (== (scan_byte c (- (.at c) digits)) 48)))
          (set (.ok c) false))
        n))
    (fn low6 ((n Int)) (returns Int) (- n (* (/ n 64) 64)))
    (fn scan_hex ((c Scan) (i Int)) (returns Int)
      (do
        (let b (scan_byte c i))
        (if (&& (>= b 48) (<= b 57)) (- b 48)
          (if (&& (>= b 97) (<= b 102)) (- b 87)
            (if (&& (>= b 65) (<= b 70)) (- b 55) -1)))))
    ; The body of a JSON string; .at is just past the opening quote.
    (fn scan_string ((c Scan)) (returns Std.Bytes)
      (do
        (let start (.at c))
        (let (mut i) start)
        (let (mut escaped) false)
        (while (&& (!= (scan_byte c i) 34) (>= (scan_byte c i) 32))
          (do
            (if (== (scan_byte c i) 92) (do (set escaped true) (set i (+ i 1))))
            (set i (+ i 1))))
        (if (!= (scan_byte c i) 34)
          (do (set (.ok c) false) (Std.Bytes.empty))
          (do
            (set (.at c) (+ i 1))
            (if (Std.Bool.not escaped)
              (Std.Clone.clone (Std.Bytes.Slice.raw_take
                (Std.Bytes.Slice.raw_drop (Std.Bytes.raw_slice (.raw c)) start) (- i start)))
              (do
                (let out (Std.Bytes.Buf.new))
                (let (mut j) start)
                (while (&& (.ok c) (< j i))
                  (do
                    (let b (scan_byte c j))
                    (if (!= b 92)
                      (do (Std.Bytes.Buf.push_byte out (Std.Byte.from_int b)) (set j (+ j 1)))
                      (do
                        (let e (scan_byte c (+ j 1)))
                        (match e
                          ((or 34 92 47) (Std.Bytes.Buf.push_byte out (Std.Byte.from_int e)))
                          (98 (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 8)))
                          (102 (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 12)))
                          (110 (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 10)))
                          (114 (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 13)))
                          (116 (Std.Bytes.Buf.push_byte out (Std.Byte.from_int 9)))
                          (117
                            (do
                              (let h0 (scan_hex c (+ j 2)))
                              (let h1 (scan_hex c (+ j 3)))
                              (let h2 (scan_hex c (+ j 4)))
                              (let h3 (scan_hex c (+ j 5)))
                              (let u (+ (* h0 4096) (+ (* h1 256) (+ (* h2 16) h3))))
                              ; Surrogates and NUL are left to the full parser.
                              (if (|| (< h0 0) (< h1 0) (< h2 0) (< h3 0) (== u 0)
                                      (&& (>= u 55296) (<= u 57343)))
                                (set (.ok c) false)
                                (if (< u 128) (Std.Bytes.Buf.push_byte out (Std.Byte.from_int u))
                                  (if (< u 2048)
                                    (do
                                      (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (+ 192 (/ u 64))))
                                      (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (+ 128 (low6 u)))))
                                    (do
                                      (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (+ 224 (/ u 4096))))
                                      (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (+ 128 (low6 (/ u 64)))))
                                      (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (+ 128 (low6 u))))))))
                              (set j (+ j 4))))
                          (_ (set (.ok c) false)))
                        (set j (+ j 2))))))
                (Std.Bytes.Buf.freeze out)))))))
    ; None: not decided here. Some None: not a match. Some (Some hit): a hit.
    (fn decode_fast ((raw Std.Bytes)) (returns (Std.Option (Std.Option Hit)))
      (do
        (let c (Scan .raw raw .at 0 .ok true))
        (scan_lit c b"{\"type\":\"")
        (if (Std.Bool.not (.ok c)) Std.Option.None
          (do
            (scan_lit c b"match\",\"data\":{\"path\":{\"text\":\"")
            (if (Std.Bool.not (.ok c))
              (if (|| (== (scan_byte c 9) 98) (== (scan_byte c 9) 101) (== (scan_byte c 9) 115)
                      (== (scan_byte c 9) 99))
                ; begin, end, summary or context: never a hit.
                (do
                  (let d (Scan .raw raw .at 9 .ok true))
                  (match (scan_byte c 9)
                    (98 (scan_lit d b"begin\""))
                    (101 (scan_lit d b"end\""))
                    (115 (scan_lit d b"summary\""))
                    (_ (scan_lit d b"context\"")))
                  (if (.ok d) (Std.Option.Some Std.Option.None) Std.Option.None))
                Std.Option.None)
              (do
                (let path (scan_string c))
                (scan_lit c b"},\"lines\":{\"text\":\"")
                (let line (scan_string c))
                (scan_lit c b"},\"line_number\":")
                (let lnum (scan_int c))
                (scan_lit c b",\"absolute_offset\":")
                (let _ (scan_int c))
                (scan_lit c b",\"submatches\":[")
                (let col
                  (if (== (scan_byte c (.at c)) 93) 0
                    (do
                      (scan_lit c b"{\"match\":{\"text\":\"")
                      (let _ (scan_string c))
                      (scan_lit c b"},\"start\":")
                      (scan_int c))))
                (if (Std.Bool.not (.ok c)) Std.Option.None
                  (if (|| (== (Std.Bytes.len path) 0) (<= lnum 0) (> col (Std.Bytes.len line)))
                    (Std.Option.Some Std.Option.None)
                    (do
                      (let n (Std.Bytes.len line))
                      (let end
                        (if (&& (> n 0) (== (Std.Byte.to_int (Std.Bytes.at line (- n 1))) 10))
                          (if (&& (> n 1) (== (Std.Byte.to_int (Std.Bytes.at line (- n 2))) 13)) (- n 2) (- n 1))
                          n))
                      (Std.Option.Some (Std.Option.Some
                        (Hit .path path
                          .text (if (== end n) line
                                  (Std.Clone.clone (Std.Bytes.Slice.raw_take (Std.Bytes.raw_slice line) end)))
                          .line lnum .column col))))))))))))
    (fn decode ((raw_event Std.Bytes)) (returns (Std.Option Hit))
      (match (decode_fast raw_event)
        ((Std.Option.Some known) known)
        (_ (decode_full raw_event))))
    (fn decode_full ((raw_event Std.Bytes)) (returns (Std.Option Hit))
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
