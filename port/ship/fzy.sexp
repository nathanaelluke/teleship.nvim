; Telescope's fzy algorithm, after Seth Warn's Lua port of John Hawthorn's fzy.
; Inputs are validated, lowercase hex encodings of Lua byte strings. All indices
; in the algorithm are zero-based; the public positions are one-based bytes.
(add
  (fn fzy_digit ((text String) (i Int)) (returns Int)
    (do
      (let c (Std.Byte.to_int (Std.String.raw_byte_at text i)))
      (if (<= c 57) (- c 48) (- c 87))))

  (fn fzy_octet ((text String) (i Int)) (returns Int)
    (do
      (let offset (* 2 i))
      (+ (* 16 (fzy_digit text offset)) (fzy_digit text (+ offset 1)))))

  (fn fzy_upper ((c Int)) (returns Bool)
    (&& (>= c 65) (<= c 90)))

  (fn fzy_fold ((c Int)) (returns Int)
    (if (fzy_upper c) (+ c 32) c))

  ; Unlike scoring, the subsequence check has no 1024-byte limit.
  (fn fzy_has_match ((a String) (b String) (n Int) (m Int)) (returns Bool)
    (do
      (let (mut i) 0)
      (let (mut j) 0)
      (while (&& (< i n) (<= (- n i) (- m j)))
        (do
          (let wanted (fzy_fold (fzy_octet a i)))
          (while (&& (< j m) (!= wanted (fzy_fold (fzy_octet b j))))
            (set j (+ j 1)))
          (if (< j m)
            (do (set i (+ i 1)) (set j (+ j 1)))
            ())))
      (== i n)))

  ; Oversized source lines still permit a subsequence test. Each frame
  ; consumes at least one complete chunk and returns the two byte offsets;
  ; there is no server-side session to invalidate on cancellation.
  (fn fzy_scan ((a String) (b String) (n Int) (m Int)) (returns String)
    (do
      (let (mut i) 0)
      (let (mut j) 0)
      (while (&& (< i n) (< j m))
        (do
          (let wanted (fzy_fold (fzy_octet a i)))
          (while (&& (< j m) (!= wanted (fzy_fold (fzy_octet b j))))
            (set j (+ j 1)))
          (if (< j m) (do (set i (+ i 1)) (set j (+ j 1))))))
      (++ (Std.Int.to_string i) (++ ":" (Std.Int.to_string j)))))

  (fn fzy_bonus ((previous Int) (current Int) (separator Int)) (returns Std.Float)
    (if (== previous separator)
      0.9
      (match previous
        (45 0.8)
        (95 0.8)
        (32 0.8)
        (46 0.6)
        (_ (if (&& (&& (>= previous 97) (<= previous 122)) (fzy_upper current))
             0.7 0.0)))))

  (fn fzy_max ((a Std.Float) (b Std.Float)) (returns Std.Float)
    (if (Std.Float.numeric_greater b a) b a))

  (fn fzy_consecutive ((n Int)) (returns String)
    (do
      (let output (Std.String.Buf.new))
      (let (mut i) 1)
      (while (<= i n)
        (do
          (if (> i 1) (Std.String.Buf.push_str output ",") ())
          (Std.String.Buf.push_int output i)
          (set i (+ i 1))))
      (Std.String.Buf.freeze output)))

  ; One byte per cell preserves the exact right-to-left traceback conditions:
  ; 0 = impossible, 1 = finite but suboptimal, 2 = optimal, 3 = optimal and
  ; consecutive. A forced diagonal step may use a suboptimal match.
  (fn fzy_traceback ((trace Std.Bytes.Buf) (n Int) (m Int)) (returns String)
    (do
      (let reversed (Std.Array.Buf.new (~capacity n)))
      (let (mut i) n)
      (let (mut j) m)
      (let (mut required) false)
      (while (&& (> i 0) (> j 0))
        (do
          (set j (- j 1))
          (let index (+ (* (- i 1) m) j))
          (let flag (Std.Byte.to_int (Std.Bytes.Buf.at trace index)))
          (if (&& (> flag 0) (|| required (>= flag 2)))
            (do
              (Std.Array.Buf.push reversed (+ j 1))
              (set required (== flag 3))
              (set i (- i 1)))
            ())))
      (let output (Std.String.Buf.new))
      (let (mut remaining) (Std.Array.Buf.len reversed))
      (while (> remaining 0)
        (do
          (set remaining (- remaining 1))
          (Std.String.Buf.push_int output (Std.Array.Buf.at reversed remaining))
          (if (> remaining 0) (Std.String.Buf.push_str output ",") ())))
      (Std.String.Buf.freeze output)))

  (fn fzy_result ((operation String) (score String) (positions String)) (returns String)
    (match operation
      ("score" score)
      ("positions" positions)
      (_ (++ score (++ ";" positions)))))

  ; D (ends in a match) and M (best prefix) need only one row each. Save the
  ; previous row's two diagonal values before updating each cell in place.
  (fn fzy_compute ((a String) (b String) (separator Int) (n Int) (m Int)
                   (need_trace Bool) (trace Std.Bytes.Buf)) (returns Std.Float)
    (do
      (let lower (Std.Array.Buf.new (~capacity m)))
      (let bonus (Std.Array.Buf.new (~capacity m)))
      (let ends (Std.Array.Buf.new (~capacity m)))
      (let best (Std.Array.Buf.new (~capacity m)))
      (let minimum Std.Float.negative_infinity)
      (let (mut previous) separator)
      (let (mut j) 0)
      (while (< j m)
        (do
          (let c (fzy_octet b j))
          (Std.Array.Buf.push lower (fzy_fold c))
          (Std.Array.Buf.push bonus (fzy_bonus previous c separator))
          (Std.Array.Buf.push ends minimum)
          (Std.Array.Buf.push best minimum)
          (set previous c)
          (set j (+ j 1))))
      (let (mut i) 0)
      (while (< i n)
        (do
          (let c (fzy_fold (fzy_octet a i)))
          (let gap (if (== (+ i 1) n) -0.005 -0.01))
          (let (mut prefix) minimum)
          (let (mut diagonal_end) minimum)
          (let (mut diagonal_best) minimum)
          (set j 0)
          (while (< j m)
            (do
              (let consecutive (+ diagonal_end 1.0))
              (let score
                (if (== c (Std.Array.Buf.at lower j))
                  (do
                    (let extra (Std.Array.Buf.at bonus j))
                    (if (== i 0)
                      (+ (* (Std.Float.from_int j) -0.005) extra)
                      (fzy_max (+ diagonal_best extra) consecutive)))
                  minimum))
              (set prefix (fzy_max score (+ prefix gap)))
              (if need_trace
                (do
                  (let flag
                    (if (Std.Float.is_finite score)
                      (if (Std.Float.numeric_equal prefix score)
                        (if (Std.Float.numeric_equal prefix consecutive) 3 2)
                        1)
                      0))
                  (Std.Bytes.Buf.push_byte trace (Std.Byte.from_int flag)))
                ())
              (set diagonal_end (Std.Array.Buf.at ends j))
              (set diagonal_best (Std.Array.Buf.at best j))
              (Std.Array.Buf.put ends (~at j) (~item score))
              (Std.Array.Buf.put best (~at j) (~item prefix))
              (set j (+ j 1))))
          (set i (+ i 1))))
      (Std.Array.Buf.at best (- m 1))))

  (fn fzy_unscored ((n Int) (m Int)) (returns Bool)
    (|| (== n 0) (== m 0) (> n 1024) (> m 1024)))

  ; get_fzy_sorter checks for a subsequence *before* handling sentinels.
  ; A smaller normalized score is better; -1 means discard.
  (fn fzy_rank ((a String) (b String) (separator Int)) (returns Std.Float)
    (do
      (let n (/ (Std.String.raw_byte_len a) 2))
      (let m (/ (Std.String.raw_byte_len b) 2))
      (if (fzy_has_match a b n m)
        (if (fzy_unscored n m) 1.0
          (if (== n m) 0.0
            (/ 1.0 (+ (fzy_compute a b separator n m false (Std.Bytes.Buf.new)) 10.25))))
        -1.0)))

  (fn fzy_request ((operation String) (a String) (b String) (separator Int)) (returns String)
    (do
      (let n (/ (Std.String.raw_byte_len a) 2))
      (let m (/ (Std.String.raw_byte_len b) 2))
      ; Upstream score/positions trust the caller to check has_match first.
      ; Equal-length nonempty inputs therefore get inf/1..n even when unequal.
      (match operation
        ("scan" (fzy_scan a b n m))
        ("match" (if (fzy_has_match a b n m) "true" "false"))
        ("rank" (Std.Float.to_string (fzy_rank a b separator)))
        (_
          (if (fzy_unscored n m)
            (fzy_result operation "-inf" "")
            (if (== n m)
              (fzy_result operation "inf" (if (== operation "score") "" (fzy_consecutive n)))
              (if (fzy_has_match a b n m)
                (do
                  (let need_trace (!= operation "score"))
                  (let trace (Std.Bytes.Buf.new (~capacity (if need_trace (* n m) 0))))
                  (let score (fzy_compute a b separator n m need_trace trace))
                  (fzy_result operation
                    (if (== operation "positions") "" (Std.Float.to_string score))
                    (if need_trace (fzy_traceback trace n m) "")))
                (fzy_result operation "-inf" ""))))))))

  ; Stable order for tied scores; report the original one-based entry indices.
  (type FzyCandidate (record (.index Int) (.score Std.Float)))
  (fn fzy_batch ((a String) (items (Std.Array String)) (separator Int)) (returns String)
    (do
      (let scores (Std.Array.Buf.new (~capacity (Std.Array.len items))))
      (let (mut i) 0)
      (for (line items)
        (do
          (set i (+ i 1))
          (let score (fzy_rank a line separator))
          (if (>= score 0.0)
            (Std.Array.Buf.push scores (FzyCandidate .index i .score score)))))
      (let sorted (Std.Array.sort_by (Std.Array.Buf.freeze scores) (~by (fn (item) (.score item)))))
      (let out (Std.String.Buf.new))
      (for (item sorted)
        (do
          (if (Std.Bool.not (Std.String.Buf.is_empty out)) (Std.String.Buf.push_str out ","))
          (Std.String.Buf.push_int out (.index item))))
      (Std.String.Buf.freeze out))))
