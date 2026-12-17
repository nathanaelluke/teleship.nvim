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
        (while (< i n)
          (do
            (let b (entry_chr s i))
            (Std.Bytes.Buf.push_byte out (Std.Bytes.at s i))
            (set i (+ i 1))
            (if (|| (== b slash) (&& expand (== b 47)))
              (if expand
                (while (== (entry_chr s i) b) (set i (+ i 1)))
                (if (== (entry_chr s i) b) (set i (+ i 1)))))))
        (let data (Std.Bytes.Buf.take out))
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

    ; Keep adaptation history scoped to the host session. A caller may page
    ; the previous paths and carry the running distinguishing depth forward.
    (fn smart ((raw String) (win Bool) (start Int) (previous (Std.Array String))) (returns String)
      (do
        (let current (parts (entry_bytes raw) win))
        (let size (Std.Array.len current))
        (let (mut best) (if (&& (>= start 1) (<= start size)) start 1))
        (for (other previous)
          (if (&& (!= other "") (!= other raw) (< best size))
            (do
              (let prior (parts (entry_bytes other) win))
              (let (mut i) best)
              (while (&& (< i size) (< i (Std.Array.len prior))
                         (== (Std.Array.at current i) (Std.Array.at prior i)))
                (set i (+ i 1)))
              (if (&& (< i size) (< i (Std.Array.len prior))) (set best (+ i 1))))))
        (smart_label current raw win best (== (Std.Array.len previous) 0))))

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

    ; Preserve leading ./ on relative display names. "/./" inside a path
    ; is simplified once; a parent traversal additionally folds components.
    (fn canonical ((raw String) (win Bool) (cwd String)) (returns String)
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

    ; Lua finds the boundaries of its user-supplied Lua pattern. Ship owns
    ; non-empty-field accounting, the split limit, and the unsplit remainder.
    (fn max_split ((raw String) (bound Int) (positions (Std.Array String))) (returns String)
      (do
        (let s (entry_bytes raw))
        (let n (Std.Bytes.len s))
        (let chunks (Std.Array.Buf.new))
        (let (mut limit) bound)
        (let (mut pos) 0)
        (let (mut i) 0)
        (let (mut ok) (== (Std.Array.len positions) (* (/ (Std.Array.len positions) 2) 2)))
        (while (&& ok (!= limit 0) (< pos n) (< i (Std.Array.len positions)))
          (do
            (let start (entry_number (Std.Array.at positions i)))
            (let end (entry_number (Std.Array.at positions (+ i 1))))
            (set ok (&& (>= start pos) (>= end start) (<= end n)))
            (if ok
              (do
                (if (> start pos)
                  (do
                    (Std.Array.Buf.push chunks (entry_sub s pos start))
                    (if (> limit 0) (set limit (- limit 1)))))
                (set pos end)
                (if (== limit 0) (Std.Array.Buf.push chunks (entry_sub s pos n)))))
            (set i (+ i 2))))
        (if (&& (!= limit 0) (|| (== pos 0) (< (+ pos 1) n)))
          (if (< pos n) (Std.Array.Buf.push chunks (entry_sub s pos n))))
        (if ok (Std.String.join (Std.Array.Buf.take chunks) (~sep ":")) "!")))

    (fn symbol_mask ((mode String) (count Int) (items (Std.Array String))) (returns String)
      (if (|| (< count 0) (> count (Std.Array.len items))) "!"
        (do
          (let out (Std.String.Buf.new))
          (let (mut i) count)
          (while (< i (Std.Array.len items))
            (do
              (let (mut pos) 0)
              (let kind (Std.Array.at items i))
              (while (&& (< pos count) (!= (Std.Array.at items pos) kind)) (set pos (+ pos 1)))
              (Std.String.Buf.push out (if (== (< pos count) (== mode "31")) "1" "0"))
              (set i (+ i 1))))
          (Std.String.Buf.take out))))

    (fn reload_mask ((name String) (packages (Std.Array String))) (returns String)
      (do
        (let out (Std.String.Buf.new))
        (for (item packages)
          (Std.String.Buf.push out
            (if (Std.Bytes.starts_with (entry_bytes item) (~prefix (entry_bytes name))) "1" "0")))
        (Std.String.Buf.take out)))
    (fn git_command ((dir String) (worktree String) (args (Std.Array String))) (returns String)
      (do
        (let command (Std.Array.Buf.new))
        (Std.Array.Buf.push command (Std.Bytes.to_hex "git"))
        (if (!= dir "")
          (do (Std.Array.Buf.push command (Std.Bytes.to_hex "--git-dir")) (Std.Array.Buf.push command dir)))
        (if (!= worktree "")
          (do (Std.Array.Buf.push command (Std.Bytes.to_hex "--work-tree")) (Std.Array.Buf.push command worktree)))
        (for (arg args) (Std.Array.Buf.push command arg))
        (Std.String.join (Std.Array.Buf.take command) (~sep ":"))))
    (fn run ((op String) (fields (Std.Array String))) (returns String)
      (match op
          ("uri" (match fields
            ([raw] (if (uri (entry_bytes raw)) "1" "0")) (_ "!")))
          ("tail" (match fields
            ([raw win] (tail (entry_bytes raw) (== win "31"))) (_ "!")))
          ("extension" (match fields
            ([raw] (extension (entry_bytes raw))) (_ "!")))
          ("location" (match fields
            ([raw] (location (entry_bytes raw))) (_ "!")))
          ("clean" (match fields
            ([raw win] (clean (entry_bytes raw) (== win "31") true)) (_ "!")))
          ("relative" (match fields
            ([raw cwd win] (relative raw cwd (== win "31"))) (_ "!")))
          ("first" (match fields
            ([raw win reverse] (filename_first raw (== win "31") (== reverse "31"))) (_ "!")))
          ("keys" (match fields
            ([raw] (entry_escape raw "keys")) (_ "!")))
          ("shorten" (match fields
            ([raw win length defaults (.. excluded)]
              (shorten raw (== win "31") (entry_number length) (== defaults "31") excluded))
            (_ "!")))
          ("smart" (match fields
            ([raw win best (.. previous)] (smart raw (== win "31") (entry_number best) previous))
            (_ "!")))
          ("absolute" (match fields
            ([raw win] (if (absolute (entry_bytes raw) (== win "31")) "1" "0")) (_ "!")))
          ("canonical" (match fields
            ([raw win cwd] (canonical raw (== win "31") cwd)) (_ "!")))
          ("normalize" (match fields
            ([raw cwd home current win] (normalize raw cwd home current (== win "31"))) (_ "!")))
          ("max-split" (match fields
            ([raw bound (.. positions)] (max_split raw (entry_number bound) positions)) (_ "!")))
          ("symbols" (match fields
            ([mode count (.. items)] (symbol_mask mode (entry_number count) items)) (_ "!")))
          ("reload" (match fields
            ([name (.. packages)] (if (== name "") "!" (reload_mask name packages))) (_ "!")))
          ("git" (match fields
            ([dir worktree (.. args)] (git_command dir worktree args)) (_ "!")))
          (_ "!"))))

  ; A smart-path comparison starts at depth 2 and only ever advances. At each
  ; depth we store the rows that actually contained the component and runs of
  ; equal values. A binary search skips all prior non-matches, even on projects
  ; containing thousands of identical basenames (e.g. many init.lua files).
  (type PathEvent (record (.row Int) (.run Int)))
  (type PathRun (record (.first Int) (.value String)))
  (type PathColumn (record (.events (Std.Array.Buf PathEvent)) (.runs (Std.Array.Buf PathRun))))
  (type PathHistory (record (.columns (mut (Std.Array.Buf PathColumn))) (.rows (mut Int))
                            (.weight (mut Int)) (.windows (mut Bool)) (.full (mut Bool))))

  (fn path_history_new () (returns PathHistory)
    (PathHistory .columns (Std.Array.Buf.new) .rows 0 .weight 0 .windows false .full false))

  (fn path_history_clear ((state PathHistory) (windows Bool)) (returns String)
    (do
      (set (.columns state) (Std.Array.Buf.new))
      (set (.rows state) 0)
      (set (.weight state) 0)
      (set (.windows state) windows)
      (set (.full state) false)
      "ok\t"))

  ; Bound native storage to a contiguous prefix. Any suffix that does not fit
  ; is compared using paged smart requests, without dropping history records.
  (fn path_history_add ((state PathHistory) (raw String) (parts (Std.Array String))) (returns Unit)
    (do
      (let count (Std.Array.len parts))
      (let charge (+ (Std.String.raw_byte_len raw) (* 96 count)))
      (if (|| (> count 512) (>= (.rows state) 65536) (> (+ (.weight state) charge) 16777216))
        (set (.full state) true))
      (if (Std.Bool.not (.full state))
        (do
          (let columns (.columns state))
          (let (mut i) 1)
          (set (.rows state) (+ (.rows state) 1))
          (set (.weight state) (+ (.weight state) charge))
          (while (< i count)
            (do
              (if (< (Std.Array.Buf.len columns) i)
                (Std.Array.Buf.push columns
                  (PathColumn .events (Std.Array.Buf.new) .runs (Std.Array.Buf.new))))
              (let column (Std.Array.Buf.at columns (- i 1)))
              (let runs (.runs column))
              (let n (Std.Array.Buf.len runs))
              (let part (Std.Array.at parts i))
              (if (|| (== n 0) (!= (.value (Std.Array.Buf.at runs (- n 1))) part))
                (Std.Array.Buf.push runs (PathRun .first (.rows state) .value part)))
              (Std.Array.Buf.push (.events column)
                (PathEvent .row (.rows state) .run (- (Std.Array.Buf.len runs) 1)))
              (set i (+ i 1))))))))

  (fn path_history_next ((column PathColumn) (from Int) (value String)) (returns Int)
    (do
      (let events (.events column))
      (let runs (.runs column))
      (let count (Std.Array.Buf.len events))
      (let (mut lo) 0)
      (let (mut hi) count)
      (while (< lo hi)
        (do
          (let mid (/ (+ lo hi) 2))
          (if (< (.row (Std.Array.Buf.at events mid)) from)
            (set lo (+ mid 1)) (set hi mid))))
      (if (>= lo count) 0
        (do
          (let event (Std.Array.Buf.at events lo))
          (let ri (.run event))
          (if (!= (.value (Std.Array.Buf.at runs ri)) value) (.row event)
            (if (< (+ ri 1) (Std.Array.Buf.len runs))
              (.first (Std.Array.Buf.at runs (+ ri 1))) 0))))))

  (fn path_history_depth ((state PathHistory) (parts (Std.Array String))) (returns Int)
    (do
      (let columns (.columns state))
      (let count (Std.Array.len parts))
      (let (mut best) 1)
      (let (mut from) 1)
      (while (&& (< best count) (<= from (.rows state)))
        (do
          (let (mut i) best)
          (let (mut next) (+ (.rows state) 1))
          (while (&& (< i count) (<= i (Std.Array.Buf.len columns)) (> next from))
            (do
              (let position (path_history_next (Std.Array.Buf.at columns (- i 1)) from (Std.Array.at parts i)))
              (if (&& (> position 0) (< position next))
                (do (set best (+ i 1)) (set next position)))
              (set i (+ i 1))))
          (set from (+ next 1))))
      best))

  (fn path_history_request ((state PathHistory) (op String) (fields (Std.Array String))) (returns String)
    (if (Std.Bool.not (entry_valid_fields fields)) "err\tinvalid path history fields"
      (match (tuple op fields)
        ((tuple "clear" []) (path_history_clear state false))
        ((tuple "clear" ["30"]) (path_history_clear state false))
        ((tuple "clear" ["31"]) (path_history_clear state true))
        ((tuple "stats" [])
          (++ "ok\t" (Std.String.join [(Std.Int.to_string (.rows state))
                         (Std.Int.to_string (.weight state)) (if (.full state) "1" "0")] (~sep ":"))))
        ((tuple "seed" paths)
          (do
            (for (raw paths)
              (if (Std.Bool.not (.full state))
                (path_history_add state raw (TelescopePath.parts (entry_bytes raw) (.windows state)))))
            (++ "ok\t" (Std.Int.to_string (.rows state)))))
        ((tuple "lookup" [raw add])
          (if (&& (!= add "30") (!= add "31")) "err\tinvalid path history mode"
            (do
              (let windows (.windows state))
              (let parts (TelescopePath.parts (entry_bytes raw) windows))
              (let depth (path_history_depth state parts))
              (let label (TelescopePath.smart_label parts raw windows depth (== (.rows state) 0)))
              (let reply (Std.String.join [(Std.Int.to_string (.rows state))
                          (Std.Int.to_string (Std.Array.len parts)) label] (~sep ":")))
              (if (> (Std.String.raw_byte_len reply) 1048560) "err\tpath history reply too large"
                (do
                  (if (== add "31") (path_history_add state raw parts))
                  (++ "ok\t" reply))))))
        (_ "err\tinvalid path history request"))))

  (fn path_request ((op String) (fields (Std.Array String))) (returns String)
    (if (entry_valid_fields fields)
      (do
        (let result (TelescopePath.run op fields))
        (if (|| (== result "!") (> (Std.String.raw_byte_len result) 1048560))
          "err\tinvalid path operation or arguments" (++ "ok\t" result)))
      "err\tinvalid path fields")))
