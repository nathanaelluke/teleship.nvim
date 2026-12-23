; Binary path transformations for the public Telescope utilities. Each string
; argument is hex-encoded independently; path bytes never go through UTF-8
; normalization. Display-cell truncation is shared with entries.sexp.
(add
  (module TelescopePath
    (fn sep ((win Bool)) (returns Int) (if win 92 47))
    (fn separator ((win Bool)) (returns String) (if win "5c" "2f"))
    (fn letter ((b Int)) (returns Bool)
      (|| (&& (>= b 65) (<= b 90)) (&& (>= b 97) (<= b 122))))
    (fn digit ((b Int)) (returns Bool) (&& (>= b 48) (<= b 57)))
    (fn scheme_char ((b Int)) (returns Bool)
      (|| (letter b) (digit b) (== b 43) (== b 45) (== b 46)))

    (fn uri ((s Std.Bytes)) (returns Bool)
      (do
        (let (mut i) 1)
        (while (scheme_char (entry_chr s i)) (set i (+ i 1)))
        (&& (letter (entry_chr s 0)) (== (entry_chr s i) 58)
            (< (+ i 1) (Std.Bytes.len s)) (!= (entry_chr s (+ i 1)) 92))))

    (fn tail ((s Std.Bytes) (win Bool)) (returns String)
      (do
        (let n (Std.Bytes.len s))
        (let (mut i) n)
        (while (&& (> i 0) (!= (entry_chr s (- i 1)) 47)
                   (|| (Std.Bool.not win) (!= (entry_chr s (- i 1)) 92)))
          (set i (- i 1)))
        (entry_sub s i n)))

    ; Keep both extension components for names such as component.test.ts.
    (fn extension ((s Std.Bytes)) (returns String)
      (do
        (let n (Std.Bytes.len s))
        (let (mut i) n)
        (let (mut start) 0)
        (let (mut found) 0)
        (while (&& (> i 0) (< found 2))
          (do
            (if (== (entry_chr s (- i 1)) 46)
              (do (set found (+ found 1)) (set start i)))
            (set i (- i 1))))
        (entry_sub s start n)))

    (fn numeric ((part String)) (returns Bool)
      (do
        (let value (Std.String.trim_ascii (entry_text part)))
        (match (Std.Float.parse value)
          (_ true)
          ((error :not_a_float)
            (do
              (let s (Std.String.to_bytes value))
              (let (mut i) (if (|| (== (entry_chr s 0) 43) (== (entry_chr s 0) 45)) 1 0))
              (let hex (&& (== (entry_chr s i) 48)
                           (|| (== (entry_chr s (+ i 1)) 120) (== (entry_chr s (+ i 1)) 88))))
              (if hex (set i (+ i 2)))
              (let start i)
              (while (&& (< i (Std.Bytes.len s))
                         (if hex (Std.Byte.is_ascii_hexdigit (Std.Bytes.at s i))
                                 (digit (entry_chr s i))))
                (set i (+ i 1)))
              (&& (> i start) (== i (Std.Bytes.len s))))))))

    ; Walk backward, not forward: schemes, drive letters and colons in
    ; filenames are data. At most two numeric suffixes are location fields.
    (fn location ((s Std.Bytes)) (returns String)
      (do
        (let (mut stop) (Std.Bytes.len s))
        (let (mut i) (- stop 1))
        (let (mut row) "")
        (let (mut column) "")
        (let (mut done) false)
        (while (&& (>= i 0) (Std.Bool.not done))
          (do
            (if (== (entry_chr s i) 58)
              (if (== (+ i 1) stop) (set stop i)
                (do
                  (let value (entry_sub s (+ i 1) stop))
                  (if (numeric value)
                    (do
                      (if (== row "") (set column "30")
                        (do (set column row) (set done true)))
                      (set row value)
                      (set stop i))
                    (set done true)))))
            (set i (- i 1))))
        (Std.String.join [(entry_sub s 0 stop) row column] (~sep ":"))))

    ; path_expand collapses complete runs of slashes, whereas make_relative
    ; follows Plenary's single replacement pass on adjacent pairs.
    (fn clean ((s Std.Bytes) (win Bool) (expand Bool)) (returns String)
      (do
        (let n (Std.Bytes.len s))
        (let out (Std.Bytes.Buf.new))
        (let slash (sep win))
        (let (mut i) 0)
        ; Nothing to collapse in most paths.
        (let ready (&& (Std.Bool.not win) (Std.Bool.not (Std.Bytes.contains s (~needle "//")))))
        (if ready (set i n))
        (while (< i n)
          (do
            (let b (entry_chr s i))
            (Std.Bytes.Buf.push_byte out (Std.Bytes.at s i))
            (set i (+ i 1))
            (if (|| (== b slash) (&& expand (== b 47)))
              (if expand
                (while (== (entry_chr s i) b) (set i (+ i 1)))
                (if (== (entry_chr s i) b) (set i (+ i 1)))))))
        (let data (if ready s (Std.Bytes.Buf.take out)))
        (let size (Std.Bytes.len data))
        (let root
          (if win
            (&& (== size 3) (|| (letter (entry_chr data 0)) (digit (entry_chr data 0)))
                (== (entry_chr data 1) 58) (== (entry_chr data 2) 92))
            (== size 1)))
        (let trim (&& (Std.Bool.not root) (> size 1) (== (entry_chr data (- size 1)) slash)))
        (entry_sub data 0 (if trim (- size 1) size))))

    (fn relative ((raw String) (cwd String) (win Bool)) (returns String)
      (do
        (let value (clean (entry_bytes raw) win false))
        (let base (clean (entry_bytes cwd) win false))
        (let root (entry_bytes base))
        (let prefix (if (== (entry_chr root (- (Std.Bytes.len root) 1)) (sep win))
                        root (entry_bytes (++ base (separator win)))))
        (let s (entry_bytes value))
        (if (== value base) "2e"
          (if (Std.Bytes.starts_with s (~prefix prefix))
            (entry_sub s (Std.Bytes.len prefix) (Std.Bytes.len s))
            value))))

    ; Split at BYTE boundaries, not by matching the ASCII hex digits "2f":
    ; the latter would split across nibbles of two unrelated bytes.
    (fn parts ((s Std.Bytes) (win Bool)) (returns (Std.Array String))
      (do
        (let items (Std.Array.Buf.new))
        (let (mut start) 0)
        (let (mut i) 0)
        (let n (Std.Bytes.len s))
        (let slash (sep win))
        (while (<= i n)
          (do
            (if (|| (== i n) (== (entry_chr s i) slash))
              (do
                (Std.Array.Buf.push items (entry_sub s start i))
                (set start (+ i 1))))
            (set i (+ i 1))))
        (Std.Array.Buf.take items)))

    (fn filename_first ((raw String) (win Bool) (reverse Bool)) (returns String)
      (do
        (let segments (parts (entry_bytes raw) win))
        (let last (- (Std.Array.len segments) 1))
        (let name (Std.Array.at segments last))
        (let dirs (Std.Array.Buf.new))
        (let (mut i) 0)
        (while (< i last)
          (do
            (Std.Array.Buf.push dirs (Std.Array.at segments (if reverse (- (- last 1) i) i)))
            (set i (+ i 1))))
        (let suffix (Std.String.join (Std.Array.Buf.take dirs) (~sep (separator win))))
        (let all (entry_bytes (++ name (++ "20" suffix))))
        (let start (entry_skip_spaces all 0))
        (let stop (entry_unpad all (Std.Bytes.len all)))
        (let label (if (> stop start) (entry_sub all start stop) ""))
        (++ label (++ ":" (Std.Int.to_string (/ (Std.String.raw_byte_len name) 2))))))
    ; Equivalent to Neovim's default shortened directory spelling. Initial
    ; dots and tildes are significant, as is the first complete UTF-8 scalar.
    (fn initial ((raw String)) (returns String)
      (do
        (let s (entry_bytes raw))
        (let (mut i) 0)
        (while (|| (== (entry_chr s i) 46) (== (entry_chr s i) 126)) (set i (+ i 1)))
        (let c (entry_chr s i))
        (let width (if (&& (>= c 194) (<= c 223)) 2
          (if (&& (>= c 224) (<= c 239)) 3 (if (&& (>= c 240) (<= c 244)) 4 1))))
        (let (mut j) (+ i 1))
        (while (&& (< j (+ i width)) (>= (entry_chr s j) 128) (<= (entry_chr s j) 191))
          (set j (+ j 1)))
        (if (== i (Std.Bytes.len s)) raw (entry_sub s 0 (if (== j (+ i width)) j (+ i 1))))))

    (fn shortened ((pieces (Std.Array String))) (returns String)
      (do
        (let out (Std.String.Buf.new))
        (let last (- (Std.Array.len pieces) 1))
        (let (mut i) 0)
        (while (< i last)
          (do
            (Std.String.Buf.push out (initial (Std.Array.at pieces i)))
            (Std.String.Buf.push out "2f")
            (set i (+ i 1))))
        (Std.String.Buf.push out (Std.Array.at pieces last))
        (Std.String.Buf.take out)))

    ; The custom-length form counts only nonempty path components when
    ; interpreting exclusions. It slices in bytes, unlike shorten_dir().
    (fn shortened_bytes ((pieces (Std.Array String)) (win Bool) (length Int)
                         (defaults Bool) (exclude (Std.Array String))) (returns String)
      (do
        (let empty (Std.Array.Buf.new))
        (let names (Std.Array.Buf.new))
        (for (part pieces)
          (if (== part "")
            (Std.Array.Buf.push empty (Std.Array.Buf.len names))
            (Std.Array.Buf.push names part)))
        (let count (Std.Array.Buf.len names))
        (let keep (Std.Array.Buf.new (~capacity count)))
        (let (mut k) 0)
        (while (< k count)
          (do
            (Std.Array.Buf.push keep (&& defaults (== (+ k 1) count)))
            (set k (+ k 1))))
        (for (slot exclude)
          (do
            (let value (entry_number slot))
            (let idx (if (< value 0) (+ value count) (- value 1)))
            (if (&& (>= idx 0) (< idx count))
              (Std.Array.Buf.put keep (~at idx) (~item true)))))
        (let separator_hex (separator win))
        (let out (Std.String.Buf.new))
        (let (mut blank) 0)
        (let (mut i) 0)
        (let tokens (- (* count 2) 1))
        (while (|| (< i tokens) (< blank (Std.Array.Buf.len empty)))
          (do
            (if (&& (< blank (Std.Array.Buf.len empty)) (<= (Std.Array.Buf.at empty blank) i))
              (do
                (Std.String.Buf.push out separator_hex)
                (set blank (+ blank 1)))
              (do
                (let idx (/ i 2))
                (if (== i (* idx 2))
                  (do
                    (let part (Std.Array.Buf.at names idx))
                    (let prefix (if (|| (Std.Array.Buf.at keep idx) (<= (/ (Std.String.raw_byte_len part) 2) length)) part
                      (Std.Bytes.to_hex (Std.Bytes.Slice.take (entry_bytes part) (~count length)))))
                    (Std.String.Buf.push out prefix))
                  (Std.String.Buf.push out separator_hex))
                (set i (+ i 1)))) ))
        (Std.String.Buf.take out)))

    (fn shorten ((raw String) (win Bool) (length Int) (defaults Bool)
                 (exclude (Std.Array String))) (returns String)
      (if (|| (< length 1) (> length 1048576)) "!"
        (do
          (let pieces (parts (entry_bytes raw) win))
          (if (&& defaults (== length 1) (Std.Bool.not win))
            (shortened pieces)
            (shortened_bytes pieces win length defaults exclude)))))

    (fn smart_label ((current (Std.Array String)) (raw String) (win Bool) (best Int) (empty Bool)) (returns String)
      (do
        (let size (Std.Array.len current))
        (let depth (if (&& (== best 1) (>= size 2)) (- size 2) best))
        (let out (Std.String.Buf.new))
        (let (mut i) (if (> depth 2) (- depth 2) 0))
        (while (< i size)
          (do
            (if (Std.Bool.not (Std.String.Buf.is_empty out)) (Std.String.Buf.push out (separator win)))
            (Std.String.Buf.push out (Std.Array.at current i))
            (set i (+ i 1))))
        (let suffix (Std.String.Buf.take out))
        (let value (if (|| empty (== suffix raw)) raw
                      (++ "2e2e" (++ (separator win) suffix))))
        (++ (Std.Int.to_string best) (++ ":" value))))

    (fn absolute ((s Std.Bytes) (win Bool)) (returns Bool)
      (if win (&& (letter (entry_chr s 0)) (== (entry_chr s 1) 58)
                  (|| (== (entry_chr s 2) 47) (== (entry_chr s 2) 92)))
        (== (entry_chr s 0) 47)))

    ; An absolute path that clean and canonical would leave as it is.
    (fn tidy ((s Std.Bytes)) (returns Bool)
      (do
        (let last (- (Std.Bytes.len s) 1))
        (let (mut i) 0)
        (while (&& (< i last)
                   (Std.Bool.not (&& (== (entry_chr s i) 47)
                     (|| (== (entry_chr s (+ i 1)) 47) (== (entry_chr s (+ i 1)) 46) (== (entry_chr s (- i 1)) 46)))))
          (set i (+ i 1)))
        (&& (== (entry_chr s 0) 47) (== i last) (!= (entry_chr s last) 47))))

    ; Preserve leading ./ on relative display names. "/./" inside a path
    ; is simplified once; a parent traversal additionally folds components.
    (fn canonical ((raw String) (win Bool) (cwd String)) (returns String)
      (if (&& (Std.Bool.not win) (Std.Bool.not (Std.Bytes.contains (entry_bytes raw) (~needle "/.")))
              (Std.Bool.not (Std.Bytes.contains (entry_bytes raw) (~needle "../"))))
        raw (simplify raw win cwd)))
    (fn simplify ((raw String) (win Bool) (cwd String)) (returns String)
      (do
        (let s (entry_bytes raw))
        (let slash (sep win))
        (let n (Std.Bytes.len s))
        (let (mut i) 0)
        (let buf (Std.Bytes.Buf.new))
        (let (mut parents) false)
        (while (< i n)
          (do
            (let b (entry_chr s i))
            (let c (entry_chr s (+ i 1)))
            (let d (entry_chr s (+ i 2)))
            (if (|| (&& (== b slash) (== c 46) (== d 46)) (&& (== b 46) (== c 46) (== d slash)))
              (set parents true))
            (Std.Bytes.Buf.push_byte buf (Std.Bytes.at s i))
            (set i (+ i (if (&& (== b slash) (== c 46) (== d slash)) 3 1)))))
        (let data (Std.Bytes.Buf.take buf))
        (if (Std.Bool.not parents) (Std.Bytes.to_hex data)
          (do
            (let abs (absolute data win))
            (let stack (Std.Array.Buf.new))
            (let (mut up) 0)
            (let (mut disk) (&& abs win))
            (for (component (parts data win))
              (if (!= component "")
                (if disk (set disk false)
                  (if (== component "2e2e")
                    (if (== (Std.Array.Buf.len stack) 0) (set up (+ up 1))
                      (Std.Array.Buf.truncate stack (- (Std.Array.Buf.len stack) 1)))
                    (Std.Array.Buf.push stack component)))))
            (let (mut depth) 0)
            (for (component (parts (entry_bytes cwd) win))
              (if (!= component "") (set depth (+ depth 1))))
            (let root
              (if (|| abs (== depth up))
                (if (&& win (> n 0)) (++ (entry_sub s 0 1) "3a5c") (separator win)) ""))
            (++ root (Std.String.join (Std.Array.Buf.take stack) (~sep (separator win))))))))

    (fn normalize ((raw String) (cwd String) (home String) (current String) (win Bool)) (returns String)
      (do
        (let short (relative raw cwd win))
        (let s (entry_bytes short))
        (let prefix (entry_bytes (++ (clean (entry_bytes home) win false) (separator win))))
        (let name
          (if (&& (!= home "") (Std.Bytes.starts_with s (~prefix prefix)))
            (++ "7e" (++ (separator win) (entry_sub s (Std.Bytes.len prefix) (Std.Bytes.len s)))) short))
        (canonical (clean (entry_bytes name) win false) win current)))

    (fn git_command ((dir String) (worktree String) (args (Std.Array String))) (returns String)
      (do
        (let command (Std.Array.Buf.new))
        (Std.Array.Buf.push command (Std.Bytes.to_hex "git"))
        (if (!= dir "")
          (do (Std.Array.Buf.push command (Std.Bytes.to_hex "--git-dir")) (Std.Array.Buf.push command dir)))
        (if (!= worktree "")
          (do (Std.Array.Buf.push command (Std.Bytes.to_hex "--work-tree")) (Std.Array.Buf.push command worktree)))
        (for (arg args) (Std.Array.Buf.push command arg))
        (Std.String.join (Std.Array.Buf.take command) (~sep ":"))))))
