; Bounded streaming ranking for picker sessions. Heap root is the least
; desirable retained item. Ties retain the order from the finder.
(add
  (type Ranking (record (.id String) (.query Std.Bytes) (.gram Int) (.sep Int)
                        (.file Bool) (.limit Int) (.next (mut Int))
                        (.items (Std.Array.Buf ScoredLine)) (.pending Std.Bytes.Buf)))
  (fn worse ((a ScoredLine) (b ScoredLine)) (returns Bool)
    (|| (> (.score a) (.score b))
        (&& (== (.score a) (.score b)) (> (.ix a) (.ix b)))))
  (fn heap_swap ((buf (Std.Array.Buf ScoredLine)) (a Int) (b Int)) (returns Unit)
    (do
      (let old (Std.Array.Buf.at buf a))
      (Std.Array.Buf.put buf (~at a) (~item (Std.Array.Buf.at buf b)))
      (Std.Array.Buf.put buf (~at b) (~item old))))
  (fn heap_add ((state Ranking) (row ScoredLine)) (returns Unit)
    (do
      (let heap (.items state))
      (let size (Std.Array.Buf.len heap))
      (if (< size (.limit state))
        (do
          (Std.Array.Buf.push heap row)
          (let (mut i) size)
          (while (> i 0)
            (do
              (let p (/ (- i 1) 2))
              (if (worse (Std.Array.Buf.at heap i) (Std.Array.Buf.at heap p))
                (do (heap_swap heap i p) (set i p))
                (set i 0)))))
        (if (worse (Std.Array.Buf.at heap 0) row)
          (do
            (Std.Array.Buf.put heap (~at 0) (~item row))
            (let (mut i) 0)
            (let (mut run) true)
            (while run
              (do
                (let left (+ (* 2 i) 1))
                (let right (+ left 1))
                (if (>= left size) (set run false)
                  (do
                    (let child (if (&& (< right size) (worse (Std.Array.Buf.at heap right) (Std.Array.Buf.at heap left))) right left))
                    (if (worse (Std.Array.Buf.at heap child) (Std.Array.Buf.at heap i))
                      (do (heap_swap heap child i) (set i child))
                      (set run false)))))))))))
  (fn rank_record ((state Ranking) (raw Std.Bytes)) (returns Unit)
    (do
      (let score (ngram_score raw (.query state) (.gram state) (.file state) (.sep state)))
      (let n (+ 1 (.next state)))
      (set (.next state) n)
      (if (>= score 0.0) (heap_add state (ScoredLine .ix n .score score)))))
  (fn rank_chunk ((state Ranking) (encoded String) (last Bool)) (returns String)
    (if (|| (Std.Bool.not (hex_payload encoded)) (> (+ (Std.Bytes.Buf.len (.pending state)) (encoded_len encoded)) 16777216))
      "err\tinvalid or oversized rank record"
      (do
        (Std.Bytes.Buf.push (.pending state) (ngram_decode encoded))
        (if last
          (do
            (rank_record state (Std.Bytes.Buf.freeze (.pending state)))
            (Std.Bytes.Buf.clear (.pending state))))
        "ok\t")))
  (fn rank_add ((state Ranking) (items (Std.Array String))) (returns String)
    (if (Std.Bool.not (valid_fields items)) "err\tinvalid rank payload"
      (do
        (let (mut i) 0)
        (while (< i (Std.Array.len items))
          (do
            (rank_record state (ngram_decode (Std.Array.at items i)))
            (set i (+ i 1))))
        "ok\t")))
  (fn rank_scores ((state Ranking) (items (Std.Array String))) (returns String)
    (do
      (let (mut ok) true)
      (for (item items)
        (do
          (let n (+ 1 (.next state)))
          (set (.next state) n)
          (if (!= item "-")
            (match (Std.Float.parse item)
              (score (if (>= score 0.0) (heap_add state (ScoredLine .ix n .score score))))
              ((error :not_a_float) (set ok false))))))
      (if ok "ok\t" "err\tinvalid custom sorter score")))
  (fn rank_finish ((state Ranking)) (returns String)
    (do
      (let items (Std.Array.Buf.freeze (.items state)))
      (let sorted (Std.Array.sort_by items (~by (fn (row) (tuple (.score row) (.ix row))))))
      (let out (Std.String.Buf.new))
      (Std.String.Buf.push_str out "ok\t")
      (let (mut i) 0)
      (while (< i (Std.Array.len sorted))
        (do
          (if (> i 0) (Std.String.Buf.push_str out ","))
          (Std.String.Buf.push_str out (Std.Int.to_string (.ix (Std.Array.at sorted i))))
          (set i (+ i 1))))
      (Std.String.Buf.freeze out))))
