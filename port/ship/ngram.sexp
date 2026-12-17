; Based on Telescope's file and generic n-gram sorters. See LICENSE.
(add
  (fn nibble ((s String) (i Int)) (returns Int)
    (do
      (let b (Std.Byte.to_int (Std.String.raw_byte_at s i)))
      (if (<= b 57) (- b 48) (- b 87))))
  (fn ngram_decode ((s String)) (returns Std.Bytes)
    (do
      (let n (encoded_len s))
      (let bytes (Std.Bytes.Buf.new (~capacity n)))
      (let (mut i) 0)
      (while (< i n)
        (do
          (Std.Bytes.Buf.push_byte bytes
            (Std.Byte.from_int (+ (* 16 (nibble s (* 2 i))) (nibble s (+ (* 2 i) 1)))))
          (set i (+ i 1))))
      (Std.Bytes.Buf.freeze bytes)))
  (fn folded ((b Std.Byte) (fold Bool)) (returns Std.Byte)
    (if fold (Std.Byte.to_ascii_lowercase b) b))
  (fn ngram_find
    ((hay Std.Bytes) (needle Std.Bytes) (offset Int) (count Int) (start Int) (fold_hay Bool) (fold_needle Bool))
    (returns Int)
    (do
      (let (mut found) -1)
      (let last (- (Std.Bytes.len hay) count))
      (let (mut i) start)
      (while (&& (< found 0) (<= i last))
        (do
          (let (mut j) 0)
          (while (&& (< j count)
            (== (folded (Std.Bytes.at hay (+ i j)) fold_hay)
                (folded (Std.Bytes.at needle (+ offset j)) fold_needle)))
            (set j (+ j 1)))
          (if (== j count) (set found (+ i 1)))
          (set i (+ i 1))))
      found))
  (fn ngram_tail ((hay Std.Bytes) (sep Int)) (returns Int)
    (do
      (let (mut i) (- (Std.Bytes.len hay) 1))
      (while (&& (>= i 0) (!= (Std.Byte.to_int (Std.Bytes.at hay i)) sep))
        (set i (- i 1)))
      (+ i 1)))
  (fn ngram_upper_matches ((x Std.Bytes) (y Std.Bytes)) (returns Int)
    (do
      (let (mut count) 0)
      (let (mut c) 65)
      (while (<= c 90)
        (do
          (let b (Std.Byte.from_int c))
          (let (mut i) 0)
          (while (&& (< i (Std.Bytes.len x)) (!= (Std.Bytes.at x i) b))
            (set i (+ i 1)))
          (if (< i (Std.Bytes.len x))
            (do
              (let (mut j) 0)
              (while (&& (< j (Std.Bytes.len y)) (!= (Std.Bytes.at y j) b))
                (set j (+ j 1)))
              (if (< j (Std.Bytes.len y)) (set count (+ count 1)))))
          (set c (+ c 1))))
      count))
  (fn ngram_score ((line Std.Bytes) (needle Std.Bytes) (gram Int) (file Bool) (sep Int)) (returns Std.Float)
    (do
      (let q (Std.Bytes.len needle))
      (let n (Std.Bytes.len line))
      (if (|| (== q 0) (< q gram)) 1.0
        (if (== n 0) -1.0
          (do
            (let grams (+ (- q gram) 1))
            (let (mut hits) 0)
            (let (mut increasing) 0)
            (let (mut prev) 0)
            (let (mut k) 0)
            (while (< k grams)
              (do
                (let hit (ngram_find line needle k gram 0 true true))
                (if (> hit 0)
                  (do
                    (set hits (+ hits 1))
                    (if (> hit prev) (set increasing (+ increasing 1)))
                    (set prev hit)))
                (set k (+ k 1))))
            (let contained (ngram_find line needle 0 q 0 true true))
            (let base
              (+ (+ (+ (/ (Std.Float.from_int (* 10 hits)) (Std.Float.from_int grams))
                        (/ (Std.Float.from_int (* (* 3 hits) gram)) (Std.Float.from_int n)))
                     (Std.Float.from_int increasing))
                  (/ (Std.Float.from_int q) (Std.Float.from_int (if (> contained 0) contained (* 2 n))))))
            (let denom
              (if file
                (* (+ base (Std.Float.from_int (ngram_upper_matches needle line)))
                   (if (> (ngram_find line needle 0 q (ngram_tail line sep) true false) 0) 2.0 1.0))
                base))
            (if (|| (== denom 0.0) (&& (> q 2) (< denom 0.5))) -1.0 (/ 1.0 denom)))))))
  (fn ngram_highlights ((needle Std.Bytes) (line Std.Bytes) (gram Int)) (returns String)
    (do
      (let n (Std.Bytes.len line))
      (let out (Std.String.Buf.new))
      (let (mut i) 0)
      (let (mut first) true)
      (while (< i n)
        (do
          (let remain (- n i))
          (let width (if (< remain gram) remain gram))
          (if (> (ngram_find needle line i width 0 false true) 0)
            (do
              (if (Std.Bool.not first) (Std.String.Buf.push_str out ","))
              (set first false)
              (Std.String.Buf.push_str out (Std.Int.to_string (+ i 1)))
              (Std.String.Buf.push_str out ":")
              (Std.String.Buf.push_str out (Std.Int.to_string (+ i gram)))))
          (set i (+ i 1))))
      (Std.String.Buf.freeze out)))
  (type ScoredLine (record (.ix Int) (.score Std.Float)))
  (fn ngram_batch ((needle Std.Bytes) (lines (Std.Array String)) (file Bool) (sep Int) (gram Int)) (returns String)
    (do
      (let scores (Std.Array.Buf.new (~capacity (Std.Array.len lines))))
      (let (mut index) 0)
      (while (< index (Std.Array.len lines))
        (do
          (let line (ngram_decode (Std.Array.at lines index)))
          (let score (ngram_score line needle gram file sep))
          (if (>= score 0.0) (Std.Array.Buf.push scores (ScoredLine .ix (+ index 1) .score score)))
          (set index (+ index 1))))
      (let sorted (Std.Array.sort_by (Std.Array.Buf.freeze scores) (~by (fn (row) (.score row)))))
      (let out (Std.String.Buf.new))
      (set index 0)
      (while (< index (Std.Array.len sorted))
        (do
          (if (> index 0) (Std.String.Buf.push_str out ","))
          (Std.String.Buf.push_str out (Std.Int.to_string (.ix (Std.Array.at sorted index))))
          (set index (+ index 1))))
      (Std.String.Buf.freeze out))))
