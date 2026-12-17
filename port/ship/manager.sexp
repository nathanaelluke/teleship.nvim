; Incremental ranking is separate from the standalone n-gram batch ranker.
; It preserves the callback order and linked-list boundary behavior of
; telescope.entry_manager, including retaining entries beyond the display cap.
(add
  (module TelescopeManager
    (fn integer ((value String)) (returns Int) (errors (:manager String))
      (match (Std.String.to_int value)
        ((Std.Option.Some n)
          (if (&& (>= n 0) (<= n 9007199254740991)) n
            (error (:manager "invalid manager index"))))
        (Std.Option.None (error (:manager "expected manager index")))))

    (fn score ((value String)) (returns Std.Float) (errors (:manager String))
      (match value
        ("inf" Std.Float.infinity)
        ("-inf" Std.Float.negative_infinity)
        ((or "nan" "-nan") Std.Float.nan)
        (_ (match (Std.Float.parse value)
            (number number)
            ((error :not_a_float) (error (:manager "invalid entry score")))))))

    (fn str ((n Int)) (returns String) (Std.Int.to_string n))
    (fn csv ((parts (Std.Array String))) (returns String)
      (Std.String.join parts (~sep ",")))

    ; A skipped result is still appended to the complete list. The first
    ; insertion is prepended without updating the worst acceptable score.
    (fn begin ((n Int) (worst Std.Float) (incoming Std.Float)) (returns String)
      (if (Std.Float.numeric_greater_or_equal incoming worst)
        "skip"
        (if (== n 0) "first" "scan")))

    ; Empty sorters produce long runs of score=1. A homogeneous run never
    ; invokes tiebreak, so it has a compact exact plan: visible prefix,
    ; tracked offset, first full-scan offset, threshold update and scan size.
    ; The single-row case is special: prepend does not change the threshold.
    (fn batch ((size Int) (limit Int) (count Int) (worst Std.Float)
               (incoming Std.Float) (uniform String))
        (returns String) (errors (:manager String))
      (do
        (if (|| (== limit 0) (> (+ size count) 9007199254740991))
          (error (:manager "invalid manager batch")))
        (let room (- limit size))
        (let track (if (&& (> room 0) (<= room count)) room 0))
        (if (Std.Float.numeric_greater_or_equal incoming worst)
          (csv ["skip" "0" (str track) "0" "0" "0"])
          (if (|| (!= uniform "1") (Std.Bool.not (Std.Float.numeric_greater_or_equal incoming 1.0)))
            "single"
            (do
              (let visible (if (< room 0) 0 (if (> room count) count room)))
              (let full (if (>= size limit) 1 (if (&& (== limit 1) (> count 1)) 2 0)))
              (let lower (if (> full 0) full (if (> limit 1) track 0)))
              (csv ["run" (str visible) (str track) (str full) (str lower) (str size)]))))))

    ; Return the unconditional action and, in order, all indices that must
    ; consult the user's tiebreak callback first. The first successful callback
    ; chooses "before" at that index, without consulting later callbacks.
    (fn scan ((n Int) (limit Int) (offset Int) (incoming Std.Float) (page String))
        (returns String) (errors (:manager String))
      (do
        (let scores (Std.String.split page (~on ",")))
        (let length (Std.Array.len scores))
        (if (|| (|| (== length 0) (> length 256)) (> (+ offset length) n))
          (error (:manager "invalid ranking page")))
        (let ties (Std.String.Buf.new))
        (let (mut index) offset)
        (let (mut action) "more")
        (while (&& (== action "more") (< (- index offset) length))
          (do
            (let current (score (Std.Array.at scores (- index offset))))
            (set index (+ index 1))
            (if (Std.Float.numeric_greater current incoming)
              (set action "before")
              (do
                (if (&& (Std.Float.numeric_less incoming 1.0)
                        (Std.Float.numeric_equal current incoming))
                  (do
                    (Std.String.Buf.push_int ties index)
                    (Std.String.Buf.push ties ":")))
                (if (>= index limit)
                  (set action "full")
                  (if (== index n) (set action "after")))))))
        (let target (if (== action "after") (+ index 1) index))
        (csv [action (str target) (str index) (Std.String.Buf.take ties)])))

    ; These are pointer-update instructions, not object IDs. In particular,
    ; place_before at track_at - 1 tracks the old node, not the new one.
    (fn shifted ((n Int) (track Int)) (returns String)
      (if (== n track) "tail" (if (> n track) "prev" "keep")))

    (fn link ((action String) (size Int) (track Int) (position Int))
        (returns String) (errors (:manager String))
      (do
        (let n (+ size 1))
        (let change
          (match action
            ("increment" "keep")
            ("append" (if (== n track) "inserted" "keep"))
            ("prepend" (if (< track 0) "keep" (shifted n track)))
            ("after"
              (if (== position track) "inserted"
                (if (< position track) (shifted n track) "keep")))
            ("before"
              (if (== position (- track 1)) "anchor"
                (if (< position track) (shifted n track) "keep")))
            (_ (error (:manager "invalid list operation")))))
        (csv [(str n) change])))

    ; Seek from the closer end and clamp the tracked node when necessary.
    (fn truncate ((size Int) (limit Int) (track Int)) (returns String)
      (if (>= limit size) "same,0,0"
        (do
          (let front (< limit (- size limit)))
          (let steps (if front (if (> limit 0) (- limit 1) 0) (- size limit)))
          (csv [(if front "head" "tail") (str steps) (if (< limit track) "1" "0")]))))

    (fn tracked ((value String)) (returns Int) (errors (:manager String))
      (if (== value "-") -1 (integer value)))

    (fn dispatch ((op String) (args (Std.Array String)))
        (returns String) (errors (:manager String))
      (match (tuple op args)
        ((tuple "begin" [size worst incoming])
          (begin (integer size) (score worst) (score incoming)))
        ((tuple "batch" [size limit count worst incoming uniform])
          (batch (integer size) (integer limit) (integer count)
                 (score worst) (score incoming) uniform))
        ((tuple "scan" [size limit offset incoming page])
          (scan (integer size) (integer limit) (integer offset) (score incoming) page))
        ((tuple "threshold" [worst candidate])
          (if (Std.Float.numeric_less (score candidate) (score worst)) "lower" "keep"))
        ((tuple "link" [action size track position])
          (link action (integer size) (tracked track) (integer position)))
        ((tuple "truncate" [size limit track])
          (truncate (integer size) (integer limit) (tracked track)))
        (_ (error (:manager "unknown manager operation"))))))

  (fn manager_request ((op String) (args (Std.Array String))) (returns String)
    (match (TelescopeManager.dispatch op args)
      (payload (++ "ok\t" payload))
      ((error (:manager message)) (++ "err\t" message)))))
