; Prompt history navigation and the simple history's write policy.
; Only cursor positions, counts and equality flags cross the wire; prompts,
; picker callbacks, file handles and global Neovim objects stay on the host.
(add
  (fn history_nat ((raw String)) (returns Int)
    (do
      (let n (Std.Option.with_default (Std.String.to_int raw) (~default -1)))
      (if (&& (>= n 0) (<= n 9007199254740991)) n -1)))

  (fn history_bit ((raw String)) (returns Bool)
    (|| (== raw "0") (== raw "1")))

  ; Reply: save pending line, new cursor ("-" preserves the cursor),
  ; return item. Previous computes its target *before* appending a draft.
  (fn history_step
      ((previous Bool) (n Int) (index Int) (wrap Bool) (pending Bool))
      (returns String)
    (if previous
      (do
        (let target (if (&& wrap (<= index 1)) n (- index 1)))
        (let save (if (&& pending (== index (+ n 1))) "1" "0"))
        (Std.String.join
          ["ok\t" save "," (if (< target 1) "-,0" (++ (Std.Int.to_string target) ",1"))]
          (~sep "")))
      (do
        (let target (if (&& wrap (>= index n)) 1 (+ index 1)))
        (if (<= target n)
          (Std.String.join ["ok\t0," (Std.Int.to_string target) ",1"] (~sep ""))
          (Std.String.join ["ok\t0," (Std.Int.to_string (+ n 1)) ",0"] (~sep ""))))))

  (fn history_append
      ((n Int) (limit Int) (nonempty Bool) (repeated Bool) (keep_cursor Bool))
      (returns String)
    (do
      (let trim (- (+ n 1) limit))
      (let action
        (if (&& nonempty (Std.Bool.not repeated))
          (if (&& (>= limit 0) (> trim 0))
            (++ "rewrite," (Std.Int.to_string trim))
            "append,0")
          "skip,0"))
      (Std.String.join ["ok\t" action (if keep_cursor ",0" ",1")] (~sep ""))))

  ; Shared cache policy. We never serialize a picker, its results, or the
  ; user's last query: the host identifies the previous snapshot by object
  ; identity, and applies this plan to the canonical newest-first list.
  (fn cache_save ((enabled Bool) (ignore Bool) (empty Bool)
                  (n Int) (limit Int) (capacity Int) (old Int))
      (returns String)
    (do
      (let insert (&& enabled (Std.Bool.not (&& ignore empty))))
      (let retain (if (&& (> limit 0) (< limit n)) limit n))
      (let available (- capacity (if insert 1 0)))
      ; A disabled resume still consumes its own old slot. An ignored empty
      ; prompt still enforces the caller's capacity on the remaining slots.
      (let previous (if (&& enabled (&& (> capacity 0) (> old available))) available old))
      (Std.String.join ["ok\t" (if insert "store" "skip") ","
        (Std.Int.to_string retain) "," (Std.Int.to_string previous)] (~sep ""))))

  (fn cache_index ((count Int) (index Int)) (returns String)
    (if (== count 0)
      "ok\tempty"
      (if (|| (< index 1) (> index count))
        "ok\tmissing"
        (++ "ok\topen," (Std.Int.to_string index)))))

  ; Native panes may have different result limits or sorting strategies on
  ; resume. Preserve the selected rank, not a now-stale window coordinate.
  (fn cache_cursor ((op String) (descending Bool) (size Int) (limit Int) (selected Int))
      (returns String)
    (do
      (let n (if (< limit size) limit size))
      (let pos (if (< selected 1) 1 (if (> selected n) n selected)))
      (let row (if (== n 0) 0 (if descending (- (+ n 1) pos) pos)))
      (if (|| (== op "save") (== op "restore"))
        (++ "ok\t" (Std.Int.to_string row))
        "err\tinvalid cache cursor operation")))

  (fn history_request ((op String) (args (Std.Array String))) (returns String)
    (match (Std.Array.append [op] args)
      ([(or "next" "prev") size cursor wrap pending]
        (do
          (let n (history_nat size))
          (let index (history_nat cursor))
          (if (&& (&& (>= n 0) (>= index 0)) (&& (history_bit wrap) (history_bit pending)))
            (history_step (== op "prev") n index (== wrap "1") (== pending "1"))
            "err\tinvalid history cursor")))
      (["append" size bound nonempty repeated keep]
        (do
          (let n (history_nat size))
          (let limit (history_nat bound))
          (if (&& (&& (>= n 0) (|| (== bound "-") (>= limit 0)))
                (&& (history_bit nonempty) (&& (history_bit repeated) (history_bit keep))))
            (history_append n limit (== nonempty "1") (== repeated "1") (== keep "1"))
            "err\tinvalid history append")))
      (["cache-save" enabled ignore empty entries bound cap before]
        (do
          (let n (history_nat entries))
          (let limit (if (== bound "-1") 0 (history_nat bound)))
          (let capacity (if (== cap "-1") 0 (history_nat cap)))
          (let previous (history_nat before))
          (if (&& (&& (history_bit enabled) (&& (history_bit ignore) (history_bit empty)))
                  (&& (&& (>= n 0) (>= limit 0)) (&& (>= capacity 0) (>= previous 0))))
            (cache_save (== enabled "1") (== ignore "1") (== empty "1") n limit capacity previous)
            "err\tinvalid cache sizes or flags")))
      (["cache-index" total requested]
        (do
          (let n (history_nat total))
          (if (>= n 0) (cache_index n (history_nat requested)) "err\tinvalid cache count")))
      (["cache-cursor" mode order size max selected]
        (do
          (let n (history_nat size))
          (let limit (history_nat max))
          (let position (history_nat selected))
          (if (&& (|| (== order "descending") (== order "ascending"))
                  (&& (>= n 0) (&& (>= limit 1) (>= position 0))))
            (cache_cursor mode (== order "descending") n limit position)
            "err\tinvalid cache cursor")))
      (["reset" size]
        (do
          (let n (history_nat size))
          (if (>= n 0)
            (++ "ok\t" (Std.Int.to_string (+ n 1)))
            "err\tinvalid history size")))
      ; Action-state select modes are not always literal editor commands.
      (["edit" mode]
        (match mode
          ("default" "ok\tedit")
          ("horizontal" "ok\tnew")
          ("vertical" "ok\tvnew")
          ("tab" "ok\ttabedit")
          ("drop" "ok\tdrop")
          ("tab drop" "ok\ttab drop")
          (_ "ok\t")))
      (_ "err\tunknown history operation"))))
