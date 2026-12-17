; Completion-driven integration-test plans. Keys have already been translated
; by Neovim. Keep encoded special keys and UTF-8 input intact across steps.
(add
  (module TelescopeHarness
    (fn input_plan ((s Std.Bytes)) (returns String)
      (do
        (let n (Std.Bytes.len s))
        (let out (Std.String.Buf.new))
        (let (mut i) 0)
        (let (mut start) 0)
        (while (< i n)
          (do
            (let b (entry_chr s i))
            (let special (&& (== b 128) (< (+ i 2) n)))
            (set i (+ i (if special 3 1)))
            (if (>= b 194)
              (while (&& (>= (entry_chr s i) 128) (<= (entry_chr s i) 191))
                (set i (+ i 1))))
            (if (|| (== i n) (&& (>= b 33) (<= b 126)) (>= b 194))
              (do
                (if (> start 0) (Std.String.Buf.push out ":"))
                (Std.String.Buf.push out (entry_sub s start i))
                (set start i)))))
        (Std.String.Buf.take out)))

    (fn compare ((kind String) (equal Bool)) (returns String)
      (do
        (let positive (|| (== kind "") (== kind "are") (== kind "_default")))
        (if (== positive equal) "1" "0")))

    (fn action ((stage String) (ok Bool)) (returns String)
      (if (Std.Bool.not ok) "finish"
        (match stage
          ("post_typed" "accept")
          ("accept" "post_close")
          ("post_close" "finish")
          (_ "invalid"))))

    (fn dispatch ((op String) (fields (Std.Array String))) (returns String)
      (match (tuple op fields)
        ((tuple "input" [keys]) (input_plan (entry_bytes keys)))
        ((tuple "best" [strategy count])
          (if (== (entry_text strategy) "ascending") "1" (Std.Int.to_string (entry_number count))))
        ((tuple "check" [kind equal]) (compare (entry_text kind) (== equal "31")))
        ((tuple "next" [stage ok]) (action (entry_text stage) (== ok "31")))
        (_ "invalid"))))

  (fn harness_request ((op String) (fields (Std.Array String))) (returns String)
    (if (entry_valid_fields fields)
      (do
        (let out (TelescopeHarness.dispatch op fields))
        (if (|| (== out "invalid") (> (Std.String.raw_byte_len out) 1048560))
          "err\tinvalid harness request" (++ "ok\t" out)))
      "err\tinvalid harness fields")))
