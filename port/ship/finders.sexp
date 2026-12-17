; Finder control, candidate enumeration and binary line framing.
; The host retains Neovim callbacks, entry objects and libuv handles. A
; generation token makes callbacks from a replaced job harmless. No finder
; state is global to the worker, so two pickers may interleave requests.
(add
  (fn finder_number ((s String)) (returns Int)
    (if (<= (Std.String.raw_byte_len s) 12)
      (Std.Option.with_default (Std.String.to_int s) (~default -1))
      -1))

  (fn finder_bit ((v String)) (returns Bool)
    (|| (== v "0") (== v "1")))

  (fn finder_transition ((phase String) (generation Int) (action String)) (returns String)
    (++ "ok\t" (Std.String.join [phase (Std.Int.to_string generation) action] (~sep ":"))))

  (fn finder_begin ((kind String) (phase String) (ticket Int)) (returns String)
    (match kind
      ("static" (finder_transition "active" ticket "static"))
      ("dynamic" (finder_transition "active" ticket "dynamic"))
      ("once"
        (match phase
          ("active" (finder_transition "active" ticket "attach"))
          ("ready" (finder_transition "replay" ticket "replay"))
          ("replay" (finder_transition "replay" ticket "replay"))
          (_ (finder_transition "active" ticket "once"))))
      (_ (finder_transition "active" ticket (if (== phase "active") "replace" "spawn")))))

  ; A cancelled static or replay visitor completes; a cancelled live visitor
  ; does not. During the first one-shot run its cache must be filled even if
  ; the current query has already changed.
  (fn finder_step ((kind String) (phase String) (gen Int) (event String) (ticket Int)) (returns String)
    (do
      (let once (== kind "once"))
      (let active (== phase "active"))
      (let opening (|| (== event "begin") (== event "close")))
      (let replay (== phase "replay"))
      (let valid
        (&& (>= gen 0) (> ticket 0)
            (|| once (== kind "static") (== kind "dynamic") (== kind "live") (== kind "legacy"))
            (|| active (== phase "idle") (&& once (|| replay (== phase "ready"))))))
      (if (Std.Bool.not valid) "err\tinvalid finder state"
        (if (if opening (<= ticket gen) (|| (!= ticket gen) (Std.Bool.not (|| active replay))))
          (finder_transition phase gen "ignore")
          (match event
            ("begin" (finder_begin kind phase ticket))
            ("close"
              (finder_transition
                (if (&& once (!= phase "idle")) "ready" "idle") ticket
                (if (&& active (|| once (== kind "live") (== kind "legacy"))) "kill" "discard")))
            ("done" (finder_transition (if once "ready" "idle") gen "complete"))
            ("empty" (finder_transition "idle" gen "complete"))
            ("error" (finder_transition "idle" gen "kill"))
            ("stop"
              (if (|| (&& once active) (== kind "legacy")) (finder_transition phase gen "continue")
                (if (|| replay (== kind "static")) (finder_transition (if once "ready" "idle") gen "complete")
                  (finder_transition "idle" gen (if (== kind "live") "kill" "discard")))))
            (_ "err\tinvalid finder event"))))))

  ; Plans address Lua values by one-based slot rather than serializing their
  ; metatables. `prepare` compacts rejected items without renumbering source
  ; indices; `once` retains holes. Pages bound wire cost for large collections.
  (fn finder_plan ((kind String) (base Int) (count Int)) (returns String)
    (do
      (let policy
        (match kind
          ("prepare" "make:compact:silent")
          ("static" "entry:none:stop")
          ("dynamic" "make:none:stop")
          ("live" "make:none:stop")
          ("once" "make:keep:all")
          ("seed" "entry:none:all")
          ("replay" "entry:none:stop")
          ("legacy" "nonempty:none:all")
          (_ "")))
      (if (|| (== policy "") (< base 0) (< count 0)) "err\tinvalid finder page"
        (do
          (let out (Std.String.Buf.new))
          (Std.String.Buf.push out "ok\t")
          (Std.String.Buf.push out policy)
          (let stop (+ base (if (< count 4096) count 4096)))
          (let (mut idx) (+ base 1))
          (while (<= idx stop)
            (do
              (let boundary (== (* (/ idx 1000) 1000) idx))
              (Std.String.Buf.push out ";")
              (Std.String.Buf.push_int out idx)
              (if (|| (== kind "live") (== kind "once") (&& (== kind "replay") boundary))
                (Std.String.Buf.push out "B"))
              (if (&& (== kind "static") boundary) (Std.String.Buf.push out "A"))
              (set idx (+ idx 1))))
          (Std.String.Buf.take out)))))

  ; Failure links for byte-aligned KMP; treating hex as ordinary text would
  ; falsely recognize 0a in e.g. 10 a0. Reuse the worker's byte helpers.
  (fn finder_prefix ((sep String)) (returns (Std.Array Int))
    (do
      (let size (encoded_len sep))
      (let failure (Std.Array.Buf.new (~capacity size)))
      (Std.Array.Buf.push failure 0)
      (let (mut k) 0)
      (let (mut j) 1)
      (while (< j size)
        (do
          (while (&& (> k 0) (Std.Bool.not (equal_octet sep j sep k)))
            (set k (Std.Array.Buf.at failure (- k 1))))
          (if (equal_octet sep j sep k) (set k (+ k 1)))
          (Std.Array.Buf.push failure k)
          (set j (+ j 1))))
      (Std.Array.Buf.take failure)))

  (fn finder_span ((out Std.String.Buf) (text String) (start Int) (count Int)) (returns Unit)
    (Std.String.Buf.push out
      (Std.String.Slice.take_bytes (Std.String.Slice.drop_bytes text (~count (* 2 start))) (~count (* 2 count)))))

  ; Output syntax: "possible-delimiter-prefix|field:field:fragment". A colon
  ; closes a field, including an empty field. Only the possible delimiter
  ; prefix returns on the next request; a very long line crosses any number of
  ; frames without being recopied on the wire. An unterminated last line is
  ; flushed once at EOF, never an extra empty record after a delimiter.
  (fn finder_lines ((sep String) (carry String) (data String) (pending Bool) (eof Bool)) (returns String)
    (do
      (let size (encoded_len sep))
      (let failure (finder_prefix sep))
      (let out (Std.String.Buf.new))
      (let (mut matched) (encoded_len carry))
      (let (mut i) 0)
      (let (mut continued) pending)
      (while (< i (encoded_len data))
        (do
          (if (Std.Bool.not (equal_octet data i "0d" 0))
            (do
              (while (&& (> matched 0) (Std.Bool.not (equal_octet sep matched data i)))
                (do
                  (let fallback (Std.Array.at failure (- matched 1)))
                  (finder_span out sep 0 (- matched fallback))
                  (set continued true)
                  (set matched fallback)))
              (if (equal_octet sep matched data i)
                (do
                  (set matched (+ matched 1))
                  (if (== matched size)
                    (do
                      (Std.String.Buf.push out ":")
                      (set continued false)
                      (set matched 0))))
                (do (finder_span out data i 1) (set continued true)))))
          (set i (+ i 1))))
      (if (&& eof (|| continued (> matched 0)))
        (do
          (finder_span out sep 0 matched)
          (Std.String.Buf.push out ":")
          (set matched 0)))
      (let response (Std.String.Buf.new))
      (Std.String.Buf.push response "ok\t")
      (finder_span response sep 0 matched)
      (Std.String.Buf.push response "|")
      (Std.String.Buf.push response (Std.String.Buf.take out))
      (Std.String.Buf.take response)))

  (fn finder_split ((sep String) (carry String) (data String) (pending String) (eof String)) (returns String)
    (if (&& (> (Std.String.raw_byte_len sep) 0) (<= (Std.String.raw_byte_len sep) 8192)
            (< (Std.String.raw_byte_len carry) (Std.String.raw_byte_len sep))
            (<= (Std.String.raw_byte_len data) 262144)
            (hex_payload sep) (hex_payload carry) (hex_payload data)
            (Std.String.starts_with sep (~prefix carry))
            (finder_bit pending) (finder_bit eof))
      (finder_lines sep carry data (== pending "1") (== eof "1"))
      "err\tinvalid finder chunk"))

  ; Host reports facts needing Lua or the local filesystem; Ship decides which
  ; command form is admissible and whether to use the positional argument tail.
  (fn finder_command ((named String) (array String) (args String) (exe String) (env String)) (returns String)
    (if (&& (== named "0") (== array "0")) "err\t'command' is required for Job:new"
      (if (&& (== named "1") (== array "1")) "err\tCannot pass both 'command' and array args"
        (if (== exe "0") "err\tExecutable not found"
          (if (== env "0") "err\t'env' has to be a table"
            (if (== args "1") "ok\texplicit" (if (== array "1") "ok\ttail" "ok\tnone")))))))

  ; Convert a typed file:row[:col] location to an entry range. The host
  ; keeps the raw string as current_line; only the filename is scored.
  (fn finder_location ((row Int) (column Int)) (returns String)
    (if (|| (< row 0) (< column 0)) "err\tinvalid picker location"
      (Std.String.join [(++ "ok\t" (Std.Int.to_string row))
        (if (> column 0) (Std.Int.to_string column) "1")
        (if (> column 0) (Std.Int.to_string (+ column 1)) "0")] (~sep ":"))))

  ; Custom picker rows are zero-based virtual buffer positions. A descending
  ; layout aligns its best item with the last row; Neovim only needs to draw
  ; occupied rows. Return the ordered manager indices with their virtual rows.
  (fn finder_row ((ascending Bool) (height Int) (index Int)) (returns Int)
    (if ascending (- index 1) (- height index)))

  (fn finder_index ((ascending Bool) (height Int) (row Int)) (returns Int)
    (if ascending (+ row 1) (- height row)))

  (fn finder_view
    ((direction String) (strategy String) (height Int) (count Int)
     (previous Int) (follow Int) (default_index Int) (empty String)) (returns String)
    (do
      (let ascending (== direction "ascending"))
      (let valid (&& (|| ascending (== direction "descending"))
        (|| (== strategy "reset") (== strategy "row") (== strategy "follow")
            (== strategy "closest") (== strategy "none"))
        (> height 0) (<= height 4096) (>= count 0) (>= default_index 0)
        (>= previous -1) (>= follow 0) (finder_bit empty)))
      (if (Std.Bool.not valid) "err\tinvalid picker layout or selection strategy"
        (do
          (let visible (if (< count height) count height))
          (let top (if ascending 0 (- height visible)))
          (let bottom (- (+ top visible) 1))
          (let best (finder_row ascending height 1))
          (let initial (if (> default_index 0) (finder_row ascending height default_index) best))
          (let target (match strategy
            ("row" (if (< previous 0) initial previous))
            ("follow" (if (< previous 0) initial
              (if (> follow 0) (finder_row ascending height follow) best)))
            ("closest" (if (== empty "1") initial best))
            (_ initial)))
          (let selected (if (|| (== visible 0) (== strategy "none")) -1
            (if (< target top) top (if (> target bottom) bottom target))))
          (let output (Std.String.Buf.new))
          (Std.String.Buf.push output "ok\t")
          (Std.String.Buf.push_int output selected)
          (let (mut row) top)
          (while (<= row bottom)
            (do
              (Std.String.Buf.push output ";")
              (Std.String.Buf.push_int output row)
              (Std.String.Buf.push output ",")
              (Std.String.Buf.push_int output (finder_index ascending height row))
              (set row (+ row 1))))
          (Std.String.Buf.take output)))))

  ; Delete from the end of a Lua list so every callback receives the intended
  ; object even when the preceding callback removed its item or vetoed.
  (fn finder_deletions ((mask String) (base Int)) (returns String)
    (do
      (let output (Std.String.Buf.new))
      (Std.String.Buf.push output "ok\t")
      (let (mut i) (Std.String.raw_byte_len mask))
      (let (mut valid) (&& (>= base 0) (<= i 65536)))
      (while (&& valid (> i 0))
        (do
          (let b (Std.Byte.to_int (Std.String.raw_byte_at mask (- i 1))))
          (if (== b 49)
            (do (Std.String.Buf.push_int output (+ base i)) (Std.String.Buf.push output ";"))
            (if (!= b 48) (set valid false)))
          (set i (- i 1))))
      (if valid (Std.String.Buf.take output) "err\tinvalid picker selection")))

  ; The legacy writer callback is delivered before Plenary checks whether
  ; the row number has passed maximum_results. Match that inclusive callback.
  (fn finder_window ((base Int) (size Int) (limit Int)) (returns String)
    (if (|| (< base 0) (< size 0) (< limit 0)) "err\tinvalid legacy result limit"
      (if (> (+ base size) limit)
        (++ "ok\t" (++ (Std.Int.to_string (if (> base limit) 0 (+ 1 (- limit base)))) ":stop"))
        (++ "ok\t" (++ (Std.Int.to_string size) ":continue")))))

  (fn finder_counter ((processed Int) (filtered Int) (marked Int) (complete String)) (returns String)
    (if (|| (< processed 0) (< filtered 0) (< marked 0) (Std.Bool.not (finder_bit complete)))
      "err\tinvalid picker counts"
      (do
        (let out (Std.String.Buf.new))
        (Std.String.Buf.push out "ok\t")
        (if (== complete "0") (Std.String.Buf.push out "*"))
        (if (|| (> processed 0) (> filtered 0))
          (do
            (Std.String.Buf.push out " ")
            (if (> marked 0)
              (do
                (Std.String.Buf.push_int out marked)
                (Std.String.Buf.push out " / ")))
            (Std.String.Buf.push_int out (- processed filtered))
            (Std.String.Buf.push out " / ")
            (Std.String.Buf.push_int out processed)))
        (Std.String.Buf.take out))))

  ; The constant sorter and n-grams shorter than one gram cannot filter
  ; or invoke tiebreak. Reuse the entry manager's uniform linked-list plan.
  (fn finder_batch ((style String) (gram Int) (length Int)) (returns String)
    (if (&& (== style "constant") (== gram 0)) "ok\tuniform"
      (if (&& (|| (== style "generic") (== style "file")) (>= gram 1) (<= gram 64) (>= length 0))
        (if (< length gram) "ok\tuniform" "ok\trank")
        "err\tinvalid finder sorter")))

  ; Incremental entry_manager ordering is not a top-k sort. All accepted
  ; items survive (even after the visible cutoff), short equal matches can
  ; move in front, and insertion exactly at the tracked slot leaves the old
  ; tracked *node* in place. Carry the visible prefix through that node;
  ; instructions address the host's original linked nodes, not entry copies.
  (type FinderRank (record (.value Std.Float) (.width Int)))

  (fn finder_ranking
    ((style String) (gram Int) (sep Int) (needle String) (before Int)
     (cutoff String) (limit Int) (tracked Int) (seed String) (page String))
    (returns String) (errors (:manager String))
    (do
      (if (|| (&& (!= style "generic") (!= style "file"))
              (< gram 1) (> gram 64) (< sep 0) (> sep 255) (Std.Bool.not (hex_payload needle))
              (< before 0) (< limit 1) (> limit 4096) (< tracked 0) (> tracked 8192)
              (> tracked before) (if (< before limit) (!= tracked 0) (< tracked limit)))
        (error (:manager "invalid fuzzy ranking page")))
      (let (mut worst) (TelescopeManager.score cutoff))
      (let (mut track) tracked)
      (let (mut total) before)
      (let (mut loops) 0)
      (let (mut full) 0)
      (let (mut rejected) 0)
      (let query (ngram_decode needle))
      (let items (Std.String.split page (~on ";")))
      (if (|| (> (Std.Array.len items) 512) (Std.Bool.not (valid_fields items)))
        (error (:manager "invalid ranking ordinals")))
      (let required (if (> tracked 0) tracked before))
      (let prior (Std.Array.Buf.new (~capacity (+ required (Std.Array.len items)))))
      (if (!= seed "")
        (for (entry (Std.String.split seed (~on ";")))
          (match (Std.String.split entry (~on ","))
            ([number length]
              (Std.Array.Buf.push prior
                (FinderRank .value (TelescopeManager.score number) .width (TelescopeManager.integer length))))
            (_ (error (:manager "invalid ranking prefix"))))))
      (if (!= (Std.Array.Buf.len prior) required)
        (error (:manager "incomplete ranking prefix")))
      (let instructions (Std.String.Buf.new))
      (let (mut sequence) 0)
      (for (raw items)
        (do
          (set sequence (+ sequence 1))
          (let width (encoded_len raw))
          (let score (ngram_score (ngram_decode raw) query gram (== style "file") sep))
          (if (< score 0.0)
            (set rejected (+ rejected 1))
            (do
              (let (mut position) 0)
              (let (mut inspected) 0)
              (let previous total)
              (set total (+ total 1))
              (if (Std.Float.numeric_less score worst)
                (do
                  (while (&& (== position 0) (< inspected previous) (< inspected limit))
                    (do
                      (let other (Std.Array.Buf.at prior inspected))
                      (set inspected (+ inspected 1))
                      (if (|| (Std.Float.numeric_greater (.value other) score)
                          (&& (< score 1.0) (Std.Float.numeric_equal score (.value other))
                              (< width (.width other))))
                        (set position inspected))))
                  (set loops (+ loops inspected))
                  (if (&& (== position 0) (== inspected limit))
                    (do (set full (+ full 1)) (set worst score))
                    (do
                      (let row (FinderRank .value score .width width))
                      (let (mut n) (Std.Array.Buf.len prior))
                      (Std.Array.Buf.push prior row)
                      (if (> position 0)
                        (do
                          (while (>= n position)
                            (do
                              (Std.Array.Buf.put prior (~at n) (~item (Std.Array.Buf.at prior (- n 1))))
                              (set n (- n 1))))
                          (Std.Array.Buf.put prior (~at n) (~item row))))
                      (if (|| (== total limit) (&& (> position 0) (== position (- limit 1))))
                        (set track limit)
                        (if (== position limit) (set track (+ track 1))))
                      (if (&& (> previous 0) (> track 0))
                        (do
                          (let boundary (.value (Std.Array.Buf.at prior (- track 1))))
                          (if (Std.Float.numeric_less boundary worst) (set worst boundary))))))))
              (Std.String.Buf.push_int instructions sequence)
              (Std.String.Buf.push instructions ",")
              (Std.String.Buf.push_int instructions position)
              (Std.String.Buf.push instructions ",")
              (Std.String.Buf.push instructions (Std.Float.to_string score))
              (Std.String.Buf.push instructions ";")))))
      (let stats (Std.String.join [(Std.Int.to_string rejected) (Std.Int.to_string loops)
              (Std.Int.to_string full) (Std.Int.to_string track) (Std.Float.to_string worst)] (~sep ":")))
      (++ "ok\t" (++ stats (++ "|" (Std.String.Buf.take instructions))))))

  (fn finder_request ((op String) (payload String)) (returns String)
    (match (Std.String.split payload (~on ":"))
      ([style gram sep needle total worst limit track seed page]
        (if (== op "rank")
          (match (finder_ranking style (finder_number gram) (finder_number sep) needle
                    (finder_number total) worst (finder_number limit) (finder_number track) seed page)
            (result result)
            ((error (:manager msg)) (++ "err\t" msg)))
          "err\tinvalid finder operation"))
      ([processed filtered marked done]
        (if (== op "counter")
          (finder_counter (finder_number processed) (finder_number filtered) (finder_number marked) done)
          "err\tinvalid finder operation"))
      ([mask base]
        (match op
          ("delete" (finder_deletions mask (finder_number base)))
          ("location" (finder_location (finder_number mask) (finder_number base)))
          (_ "err\tinvalid finder operation")))
      ([direction strategy height count previous follow initial empty]
        (if (&& (== op "view") (|| (== previous "-1") (>= (finder_number previous) 0)))
          (finder_view direction strategy (finder_number height) (finder_number count)
            (finder_number previous) (finder_number follow) (finder_number initial) empty)
          "err\tinvalid finder operation"))
      ([direction height value]
        (match op
          ("batch" (finder_batch direction (finder_number height) (finder_number value)))
          ("plan" (finder_plan direction (finder_number height) (finder_number value)))
          ("window" (finder_window (finder_number direction) (finder_number height) (finder_number value)))
          (_
          (if (&& (|| (== op "row") (== op "index"))
                  (|| (== direction "ascending") (== direction "descending"))
                  (> (finder_number height) 0) (>= (finder_number value) 0))
            (++ "ok\t" (Std.Int.to_string
              (if (== op "row")
                (finder_row (== direction "ascending") (finder_number height) (finder_number value))
                (finder_index (== direction "ascending") (finder_number height) (finder_number value)))))
            "err\tinvalid picker position"))))
      ([a b c d e]
        (match op
          ("step" (finder_step a b (finder_number c) d (finder_number e)))
          ("lines" (finder_split a b c d e))
          ("command"
            (if (&& (finder_bit a) (finder_bit b) (finder_bit c) (finder_bit d) (finder_bit e))
              (finder_command a b c d e) "err\tinvalid finder command flags"))
          (_ "err\tinvalid finder operation")))
      (_ "err\tinvalid finder arguments"))))
