; Transport messages contain one ASCII tab-separated, newline-terminated request.
; Non-ASCII or arbitrary path bytes are transported as lowercase hex.
(add
  (fn hex_payload ((value String)) (returns Bool)
    (do
      (let size (Std.String.raw_byte_len value))
      (let (mut ok) (== (* (/ size 2) 2) size))
      (let (mut index) 0)
      (while (&& ok (< index size))
        (do
          (let b (Std.Byte.to_int (Std.String.raw_byte_at value index)))
          (set ok (|| (&& (>= b 48) (<= b 57)) (&& (>= b 97) (<= b 102))))
          (set index (+ index 1))))
      ok))
  (fn worker_int ((value String)) (returns Int)
    (Std.Option.with_default (Std.String.to_int value) (~default -1)))
  (fn score_reply ((style String) (gram Int) (sep Int) (a String) (b String)) (returns String)
    (if (&& (>= gram 1) (<= gram 64) (hex_payload a) (hex_payload b))
      (++ "ok\t" (Std.Float.to_string (ngram_score (ngram_decode b) (ngram_decode a) gram (== style "file") sep)))
      "err\tinvalid ngram request"))
  (fn batch_reply ((style String) (gram Int) (sep Int) (a String) (items (Std.Array String))) (returns String)
    (do
      (let (mut valid) (&& (>= gram 1) (<= gram 64) (hex_payload a)))
      (let (mut i) 0)
      (while (&& valid (< i (Std.Array.len items)))
        (do (set valid (hex_payload (Std.Array.at items i))) (set i (+ i 1))))
      (if valid
        (++ "ok\t" (ngram_batch (ngram_decode a) items (== style "file") sep gram))
        "err\tinvalid ngram batch")))
  (fn valid_fields ((items (Std.Array String))) (returns Bool)
    (do
      (let (mut valid) true)
      (let (mut i) 0)
      (while (&& valid (< i (Std.Array.len items)))
        (do (set valid (hex_payload (Std.Array.at items i))) (set i (+ i 1))))
      valid))
  (type WorkerState (record (.rank (mut (Std.Option Ranking))) (.paths PathHistory)))
  (fn response ((state WorkerState) (line String)) (returns String)
    (match (Std.String.split line (~on "\t"))
      (["hello"] "ok\t1")
      (["rank-open" id style gram sep max needle]
        (do
          (let n (worker_int gram))
          (let k (worker_int max))
          (if (&& (&& (>= n 1) (<= n 64)) (&& (&& (>= k 1) (<= k 4096)) (hex_payload needle)))
            (do
              (set (.rank state)
                (Std.Option.Some (Ranking .id id .query (ngram_decode needle) .gram n
                  .sep (worker_int sep) .file (== style "file") .limit k .next 0
                  .items (Std.Array.Buf.new (~capacity k)) .pending (Std.Bytes.Buf.new))))
              "ok\t")
            "err\tinvalid ranking options")))
      (["rank-add" id (.. items)]
        (match (.rank state)
          ((Std.Option.Some r) (if (== (.id r) id) (rank_add r items) "err\tstale rank id"))
          (_ "err\tno rank session")))
      (["rank-scores" id (.. items)]
        (match (.rank state)
          ((Std.Option.Some r) (if (== (.id r) id) (rank_scores r items) "err\tstale rank id"))
          (_ "err\tno rank session")))
      (["rank-chunk" id final payload]
        (match (.rank state)
          ((Std.Option.Some r)
            (if (&& (== (.id r) id) (|| (== final "0") (== final "1")))
              (rank_chunk r payload (== final "1")) "err\tstale or invalid rank chunk"))
          (_ "err\tno rank session")))
      (["rank-abort" id]
        (match (.rank state)
          ((Std.Option.Some r)
            (do (if (== (.id r) id) (set (.rank state) Std.Option.None)) "ok\t"))
          (_ "ok\t")))
      (["rank-end" id]
        (match (.rank state)
          ((Std.Option.Some r)
            (if (== (.id r) id) (do (set (.rank state) Std.Option.None) (rank_finish r))
              "err\tstale rank id"))
          (_ "err\tno rank session")))
      (["distance" a b]
        (if (&& (hex_payload a) (hex_payload b))
          (++ "ok\t" (Std.Int.to_string (distance a b)))
          "err\tinvalid hex payload"))
      (["sorter" op arg a b]
        (if (&& (hex_payload a) (hex_payload b))
          (++ "ok\t" (sorter_request op (worker_int arg) a b))
          "err\tinvalid sorter payload"))
      (["preview" op (.. items)] (preview_request op items))
      (["entry" op (.. fields)] (entry_request op fields))
      (["layout" payload] (layout_request payload))
      (["mapping" op (.. args)] (mapping_request op args))
      (["command" op (.. fields)] (command_request op fields))
      (["harness" op (.. fields)] (harness_request op fields))
      (["log" op (.. fields)] (log_request op fields))
      (["action" op (.. args)] (action_request op args))
      (["path" op (.. fields)] (path_request op fields))
      (["path-smart" op (.. fields)] (path_history_request (.paths state) op fields))
      (["tags" op (.. fields)] (tags_request op fields))
      (["config" kind user prior] (config_request kind user prior))
      (["manager" op (.. args)] (manager_request op args))
      (["history" op (.. args)] (history_request op args))
      (["file-plan" flags available term (.. dirs)] (file_request flags available term dirs))
      (["rg-json" (.. records)] (rg_reply records))
      (["grep-mode" (.. fields)] (grep_mode_reply fields))
      (["git-picker" (.. fields)] (git_picker_reply fields))
      (["git-action" op selected other status ref] (git_action_reply op selected other status ref))
      (["git-range" first last file] (git_range_reply first last file))
      (["git-status" payload] (git_status_reply payload))
      (["finder" op payload] (finder_request op payload))
      (["scroll" op sort max count row] (selection_scroll op sort max count row))
      (["multi" op serial current] (selection_multi op serial current))
      (["multi_order" ids] (selection_order ids))
      (["fzy-batch" sep a (.. items)]
        (if (&& (hex_payload a) (valid_fields items))
          (++ "ok\t" (fzy_batch a items (worker_int sep)))
          "err\tinvalid fzy batch"))
      (["fzy" op a b sep]
        (if (&& (|| (|| (== op "match") (== op "score")) (|| (|| (== op "positions") (== op "both")) (|| (== op "rank") (== op "scan")))) (&& (hex_payload a) (hex_payload b)))
          (++ "ok\t" (fzy_request op a b (worker_int sep)))
          "err\tinvalid fzy payload"))
      (["ngram" style gram sep a b]
        (score_reply style (worker_int gram) (worker_int sep) a b))
      (["ngram-highlight" gram a b]
        (do
          (let n (worker_int gram))
          (if (&& (>= n 1) (<= n 64) (hex_payload a) (hex_payload b))
            (++ "ok\t" (ngram_highlights (ngram_decode a) (ngram_decode b) n))
            "err\tinvalid ngram highlight request")))
      (["ngram-highlights" gram a (.. items)]
        (do
          (let n (worker_int gram))
          (if (&& (>= n 1) (<= n 64) (hex_payload a) (valid_fields items))
            (do
              (let query (ngram_decode a))
              (let out (Std.String.Buf.new))
              (Std.String.Buf.push_str out "ok\t")
              (let (mut i) 0)
              (while (< i (Std.Array.len items))
                (do
                  (if (> i 0) (Std.String.Buf.push_str out ";"))
                  (Std.String.Buf.push_str out (ngram_highlights query (ngram_decode (Std.Array.at items i)) n))
                  (set i (+ i 1))))
              (Std.String.Buf.freeze out))
            "err\tinvalid ngram highlight batch")))
      (["ngram-batch" style gram sep a (.. items)]
        (batch_reply style (worker_int gram) (worker_int sep) a items))
      (_ "err\tunknown request")))
  (fn (program) worker ((args (Std.Array String))) (returns Std.Exit)
    (effects Std.Console.Service Std.Console.Stdin.Service)
    (do
      (let reader (Std.Io.BufferedReader.of (Std.Console.stdin)))
      (let dst (Std.Bytes.Buf.new))
      (let state (WorkerState .rank Std.Option.None .paths (path_history_new)))
      (let (mut running) true)
      (let (mut code) Std.Exit.Success)
      (while running
        (do
          (Std.Bytes.Buf.clear dst)
          (match (Std.Io.BufRead.line reader dst (~max_bytes 1048576))
            (got
              (if got
                (do
                  (Std.Console.Service.print
                    (match (Std.Bytes.to_utf8 (Std.Bytes.Buf.freeze dst))
                      ((Std.Option.Some line) (response state line))
                      (Std.Option.None "err\tinvalid UTF-8 frame")))
                  (Std.Console.Service.flush))
                (set running false)))
            ((error e)
              (do
                (Std.Console.Service.eprint "invalid or unreadable worker frame")
                (set code (Std.Exit.Failure 2))
                (set running false))))))
      code)))
