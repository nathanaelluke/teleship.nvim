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
  ; One-based position of needle[offset, offset + count) in hay, or -1. Finds
  ; places where both the first and the last byte fit, sixteen at a time, then
  ; compares the bytes in between.
  (fn ngram_find
    ((hay Std.Bytes) (needle Std.Bytes) (offset Int) (count Int) (start Int) (fold_hay Bool) (fold_needle Bool))
    (returns Int)
    (do
      (let end (+ 1 (- (Std.Bytes.len hay) count)))
      (if (== count 0) (if (< start end) (+ start 1) -1)
        (do
          (let far (- count 1))
          (let first (folded (Std.Bytes.at needle offset) fold_needle))
          (let last (folded (Std.Bytes.at needle (+ offset far)) fold_needle))
          ; A folded haystack holds no uppercase letters.
          (let never (&& fold_hay (|| (Std.Byte.is_ascii_uppercase first) (Std.Byte.is_ascii_uppercase last))))
          (let (mut found) -1)
          (let (mut i) (if never end start))
          (if (>= end 16)
            (do
              (let view (Std.Bytes.raw_slice hay))
              (let first_low (Std.Simd.U8x16.splat first))
              (let first_up (Std.Simd.U8x16.splat (if fold_hay (Std.Byte.to_ascii_uppercase first) first)))
              (let last_low (Std.Simd.U8x16.splat last))
              (let last_up (Std.Simd.U8x16.splat (if fold_hay (Std.Byte.to_ascii_uppercase last) last)))
              (while (< i end)
                (do
                  ; The last block overlaps the one before it.
                  (let at (if (> (+ i 16) end) (- end 16) i))
                  (let heads (Std.Simd.U8x16.raw_load_bytes view at))
                  (let tails (Std.Simd.U8x16.raw_load_bytes view (+ at far)))
                  (let hits (Std.Bits.shift_right (Std.Simd.Mask8x16.bitmask (Std.Simd.Mask8x16.and
                    (Std.Simd.Mask8x16.or (Std.Simd.U8x16.eq heads first_low) (Std.Simd.U8x16.eq heads first_up))
                    (Std.Simd.Mask8x16.or (Std.Simd.U8x16.eq tails last_low) (Std.Simd.U8x16.eq tails last_up))))
                    (~by (- i at))))
                  (if (== hits 0x0) (set i (+ at 16))
                    (do
                      (set i (+ i (Std.Bits.trailing_zeros hits)))
                      (if (ngram_at hay needle offset far i fold_hay fold_needle)
                        (do (set found (+ i 1)) (set i end))
                        (set i (+ i 1))))))))
            (while (< i end)
              (if (&& (== (folded (Std.Bytes.at hay i) fold_hay) first)
                      (ngram_at hay needle offset count i fold_hay fold_needle))
                (do (set found (+ i 1)) (set i end))
                (set i (+ i 1)))))
          found))))
  ; Whether bytes 1 to stop - 1 of the gram match at `at`.
  (fn ngram_at ((hay Std.Bytes) (needle Std.Bytes) (offset Int) (stop Int) (at Int)
                (fold_hay Bool) (fold_needle Bool)) (returns Bool)
    (do
      (let (mut j) 1)
      (while (&& (< j stop)
        (== (folded (Std.Bytes.at hay (+ at j)) fold_hay)
            (folded (Std.Bytes.at needle (+ offset j)) fold_needle)))
        (set j (+ j 1)))
      (>= j stop)))
  (fn ngram_tail ((hay Std.Bytes) (sep Int)) (returns Int)
    (do
      (let (mut i) (- (Std.Bytes.len hay) 1))
      (while (&& (>= i 0) (!= (Std.Byte.to_int (Std.Bytes.at hay i)) sep))
        (set i (- i 1)))
      (+ i 1)))
  ; One bit for each of A-Z in the text.
  (fn upper_set ((text Std.Bytes)) (returns Std.Bits)
    (do
      (let (mut seen) 0x0)
      (let (mut i) 0)
      (while (< i (Std.Bytes.len text))
        (do
          (let c (- (Std.Byte.to_int (Std.Bytes.at text i)) 65))
          (if (&& (>= c 0) (< c 26)) (set seen (Std.Bits.or seen (Std.Bits.shift_left 0x1 (~by c)))))
          (set i (+ i 1))))
      seen))
  (fn ngram_upper_matches ((x Std.Bytes) (y Std.Bytes)) (returns Int)
    (Std.Bits.count_ones (Std.Bits.and (upper_set x) (upper_set y))))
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
            ; The whole query is only there if every part of it is.
            (let contained (if (< hits grams) -1 (ngram_find line needle 0 q 0 true true)))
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
  (fn byte_bit ((byte Std.Byte)) (returns Std.Bits)
    (Std.Bits.shift_left 0x1 (~by (Std.Int.remainder (Std.Byte.to_int byte) 64))))
  ; Matching spans as start, finish pairs, one-based and inclusive.
  (fn ngram_highlights ((needle Std.Bytes) (line Std.Bytes) (gram Int)) (returns (Std.Array.Buf Int))
    (do
      (let n (Std.Bytes.len line))
      (let out (Std.Array.Buf.new))
      ; One bit per byte value modulo 64, to skip most of the line quickly.
      (let (mut present) 0x0)
      (let (mut i) 0)
      (while (< i (Std.Bytes.len needle))
        (do (set present (Std.Bits.or present (byte_bit (Std.Bytes.at needle i)))) (set i (+ i 1))))
      (set i 0)
      (while (< i n)
        (do
          (let remain (- n i))
          (let width (if (< remain gram) remain gram))
          (if (&& (!= (Std.Bits.and present (byte_bit (folded (Std.Bytes.at line i) true))) 0x0)
                  (> (ngram_find needle line i width 0 false true) 0))
            (do
              (Std.Array.Buf.push out (+ i 1))
              (Std.Array.Buf.push out (+ i gram))))
          (set i (+ i 1))))
      out))
  (type ScoredLine (record (.ix Int) (.score Std.Float))))
