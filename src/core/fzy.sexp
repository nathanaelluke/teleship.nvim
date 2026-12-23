; Telescope's fzy algorithm, after Seth Warn's Lua port of John Hawthorn's fzy.
; Inputs are raw Lua byte strings. All indices in the algorithm are
; zero-based; the public positions are one-based bytes.
(add
  (fn fzy_octet ((text Std.Bytes) (i Int)) (returns Int)
    (Std.Byte.to_int (Std.Bytes.at text i)))

  (fn fzy_upper ((c Int)) (returns Bool)
    (&& (>= c 65) (<= c 90)))

  ; First index at or after `from` holding either byte, or `size`. Looks at
  ; sixteen bytes at a time; the last block overlaps the one before it.
  (fn byte_scan ((data Std.Bytes) (size Int) (from Int) (a Std.Byte) (b Std.Byte)) (returns Int)
    (do
      (let (mut at) from)
      (let (mut found) size)
      (if (>= size 16)
        (do
          (let view (Std.Bytes.raw_slice data))
          (let first (Std.Simd.U8x16.splat a))
          (let second (Std.Simd.U8x16.splat b))
          (while (< at size)
            (do
              (let start (if (> (+ at 16) size) (- size 16) at))
              (let block (Std.Simd.U8x16.raw_load_bytes view start))
              (let hits (Std.Bits.shift_right (Std.Simd.Mask8x16.bitmask (Std.Simd.Mask8x16.or
                (Std.Simd.U8x16.eq block first) (Std.Simd.U8x16.eq block second))) (~by (- at start))))
              (if (== hits 0x0) (set at (+ start 16))
                (do
                  (set found (+ at (Std.Bits.trailing_zeros hits)))
                  (set at size))))))
        (while (< at size)
          (do
            (let c (Std.Bytes.at data at))
            (if (|| (== c a) (== c b))
              (do (set found at) (set at size))
              (set at (+ at 1))))))
      found))

  ; Unlike scoring, the subsequence check has no 1024-byte limit.
  (fn fzy_has_match ((a Std.Bytes) (b Std.Bytes) (n Int) (m Int)) (returns Bool)
    (do
      (let (mut i) 0)
      (let (mut j) 0)
      (while (&& (< i n) (<= (- n i) (- m j)))
        (do
          (let wanted (Std.Bytes.at a i))
          (set j (+ 1 (byte_scan b m j (Std.Byte.to_ascii_lowercase wanted) (Std.Byte.to_ascii_uppercase wanted))))
          (if (<= j m) (set i (+ i 1)))))
      (== i n)))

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

  ; One byte per cell preserves the exact right-to-left traceback conditions:
  ; 0 = impossible, 1 = finite but suboptimal, 2 = optimal, 3 = optimal and
  ; consecutive. A forced diagonal step may use a suboptimal match.
  ; Returns the matched one-based positions, last one first.
  (fn fzy_traceback ((trace Std.Bytes.Buf) (n Int) (m Int)) (returns (Std.Array.Buf Int))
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
      reversed))

  ; D (ends in a match) and M (best prefix) need only one row each, kept side
  ; by side in `cells`, which callers can reuse between candidates. Save the
  ; previous row's two diagonal values before updating each cell in place.
  ; Row i can only matter from the first place its byte can go, up to where
  ; the rest of the needle still fits. Everything outside is impossible.
  ; The caller has checked that b contains a.
  (fn fzy_compute ((a Std.Bytes) (b Std.Bytes) (separator Int) (n Int) (m Int)
                   (need_trace Bool) (trace Std.Bytes.Buf) (cells (Std.Array.Buf Std.Float))) (returns Std.Float)
    (do
      (let minimum Std.Float.negative_infinity)
      (while (< (Std.Array.Buf.len cells) (* 2 m)) (Std.Array.Buf.push cells minimum))
      (if need_trace (Std.Bytes.Buf.reserve_zeros trace (~count (* n m))))
      (let (mut first) 0)
      (let (mut result) minimum)
      (let (mut i) 0)
      (while (< i n)
        (do
          (let wanted (Std.Bytes.at a i))
          (let lower (Std.Byte.to_ascii_lowercase wanted))
          (let upper (Std.Byte.to_ascii_uppercase wanted))
          (let gap (if (== (+ i 1) n) -0.005 -0.01))
          (let last (- m (- (- n i) 1)))
          (let (mut j) (byte_scan b m first lower upper))
          (set first (+ j 1))
          (let (mut prefix) minimum)
          (let (mut diagonal_end) (if (== i 0) minimum (Std.Array.Buf.at cells (- (* 2 j) 2))))
          (let (mut diagonal_best) (if (== i 0) minimum (Std.Array.Buf.at cells (- (* 2 j) 1))))
          (while (< j last)
            (do
              (let byte (Std.Bytes.at b j))
              (let consecutive (+ diagonal_end 1.0))
              (let score
                (if (|| (== byte lower) (== byte upper))
                  (do
                    (let extra (fzy_bonus (if (== j 0) separator (fzy_octet b (- j 1)))
                                          (Std.Byte.to_int byte) separator))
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
                        (if (&& (> i 0) (Std.Float.numeric_equal prefix consecutive)) 3 2)
                        1)
                      0))
                  (Std.Bytes.Buf.set_byte trace (~at (+ (* i m) j)) (~byte (Std.Byte.from_int flag))))
                ())
              (set diagonal_end (Std.Array.Buf.at cells (* 2 j)))
              (set diagonal_best (Std.Array.Buf.at cells (+ (* 2 j) 1)))
              (Std.Array.Buf.put cells (~at (* 2 j)) (~item score))
              (Std.Array.Buf.put cells (~at (+ (* 2 j) 1)) (~item prefix))
              (set j (+ j 1))))
          (set result prefix)
          (set i (+ i 1))))
      result))

  (fn fzy_unscored ((n Int) (m Int)) (returns Bool)
    (|| (== n 0) (== m 0) (> n 1024) (> m 1024)))

  ; get_fzy_sorter checks for a subsequence *before* handling sentinels.
  ; A smaller normalized score is better; -1 means discard.
  (fn fzy_rank ((a Std.Bytes) (b Std.Bytes) (separator Int)) (returns Std.Float)
    (fzy_rank_with a b separator Std.Option.None))
  (fn fzy_rank_with ((a Std.Bytes) (b Std.Bytes) (separator Int)
                     (scratch (Std.Option (Std.Array.Buf Std.Float)))) (returns Std.Float)
    (do
      (let n (Std.Bytes.len a))
      (let m (Std.Bytes.len b))
      (if (fzy_has_match a b n m)
        (if (fzy_unscored n m) 1.0
          (if (== n m) 0.0
            (do
              (let cells (match scratch
                ((Std.Option.Some cells) cells)
                (_ (Std.Array.Buf.new (~capacity (* 2 m))))))
              (/ 1.0 (+ (fzy_compute a b separator n m false (Std.Bytes.Buf.new) cells) 10.25)))))
        -1.0))))
