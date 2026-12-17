; Telescope sorter policies. The host supplies Neovim's smartcase setting,
; callback-owned entry indices and any user-defined tag pattern captures.
(add
  (fn sorter_space ((b Std.Byte)) (returns Bool)
    (do
      (let c (Std.Byte.to_int b))
      (|| (== c 32) (&& (>= c 9) (<= c 13)))))

  (fn sorter_has_upper ((s Std.Bytes)) (returns Bool)
    (do
      (let (mut i) 0)
      (let (mut upper) false)
      (while (&& (< i (Std.Bytes.len s)) (Std.Bool.not upper))
        (do
          (let c (Std.Byte.to_int (Std.Bytes.at s i)))
          (set upper (&& (>= c 65) (<= c 90)))
          (set i (+ i 1))))
      upper))

  ; The ordinary matcher lowercases the display (unless smartcase is active
  ; and the prompt contains uppercase). Only prefilter lowercases both inputs.
  (fn sorter_substrings ((operation String) (smartcase Bool)
                         (prompt Std.Bytes) (display Std.Bytes)) (returns String)
    (do
      (let prefilter (== operation "prefilter"))
      (let highlight (== operation "highlight"))
      (let fold_display (|| prefilter (Std.Bool.not (&& smartcase (sorter_has_upper prompt)))))
      (let out (Std.String.Buf.new))
      (let n (Std.Bytes.len prompt))
      (let (mut ok) true)
      (let (mut start) 0)
      ; Match utils.max_split's initial cursor 0 and later 1-based cursors.
      ; Consequently, it skips a final one-byte word following whitespace.
      (while (&& (|| ok highlight) (< start n) (|| (== start 0) (< (+ start 1) n)))
        (do
          (let (mut stop) start)
          (while (&& (< stop n) (Std.Bool.not (sorter_space (Std.Bytes.at prompt stop))))
            (set stop (+ stop 1)))
          (if (> stop start)
            (do
              (let width (- stop start))
              (let position (ngram_find display prompt start width 0 fold_display prefilter))
              (if (< position 1)
                (set ok false)
                (if highlight
                  (do
                    (if (Std.Bool.not (Std.String.Buf.is_empty out))
                      (Std.String.Buf.push_str out ","))
                    (Std.String.Buf.push_int out position)
                    (Std.String.Buf.push_str out ":")
                    (Std.String.Buf.push_int out (- (+ position width) 1)))))))
          (set start (+ stop 1))))
      (if highlight (Std.String.Buf.freeze out) (if ok "true" "false"))))

  ; min(pow(index, 0.25), 2) for nonnegative integral entry indices. All 16
  ; non-saturated factors fit in a table. sqrt(sqrt(x)) double-rounds for
  ; 7, 8 and 15, which can change tied results.
  (fn sorter_index_weight ((index Int)) (returns Std.Float)
    (match index
      (0 0.0)
      (1 1.0)
      (2 1.189207115002721)
      (3 1.3160740129524924)
      (4 1.4142135623730951)
      (5 1.4953487812212205)
      (6 1.5650845800732873)
      (7 1.6265765616977856)
      (8 1.681792830507429)
      (9 1.7320508075688772)
      (10 1.7782794100389228)
      (11 1.8211602868378718)
      (12 1.8612097182041991)
      (13 1.8988289221159418)
      (14 1.9343364202676694)
      (15 1.9679896712654303)
      (_ 2.0)))

  (fn sorter_request ((operation String) (arg Int) (a String) (b String)) (returns String)
    (do
      (let prompt (ngram_decode a))
      (let display (ngram_decode b))
      (if (== operation "bias")
        (do
          (let base (ngram_score display prompt 2 false 0))
          (Std.Float.to_string
            (if (< base 0.0) -1.0
              (if (== base 0.0) (Std.Float.from_int arg)
                (* base (sorter_index_weight arg))))))
        (sorter_substrings operation (== arg 1) prompt display)))))
