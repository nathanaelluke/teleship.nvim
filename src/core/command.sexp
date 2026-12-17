; :Telescope argument splitting, completion and the picker catalog.
; Strings cross the worker boundary as hexadecimal byte sequences.
(add
  (module TelescopeCommand
    (fn text ((s String)) (returns String) (entry_text s))
    (fn is_digit ((c Int)) (returns Bool) (&& (>= c 48) (<= c 57)))
    (fn is_letter ((c Int)) (returns Bool)
      (|| (== c 95) (&& (>= c 65) (<= c 90)) (&& (>= c 97) (<= c 122))))

    (fn arguments ((args (Std.Array String))) (returns String)
      (do
        (let (mut theme) "")
        (let (mut subcommand) "")
        (let values (Std.String.Buf.new))
        (for (arg args)
          (do
            (let raw (entry_bytes arg))
            (let n (Std.Bytes.len raw))
            (let (mut i) 0)
            (while (&& (< i n) (!= (entry_chr raw i) 61)) (set i (+ i 1)))
            (if (== i n)
              (set subcommand (if (== arg "22") "" arg))
              (do
                (let key (entry_sub raw 0 i))
                (let param (entry_sub raw (+ i 1) n))
                (if (== (text key) "theme")
                  (set theme param)
                  (do
                    (Std.String.Buf.push_str values ",")
                    (Std.String.Buf.push_str values key)
                    (Std.String.Buf.push_str values ":")
                    (Std.String.Buf.push_str values param)))))))
        (++ theme (++ ":" (++ subcommand (Std.String.Buf.freeze values))))))

    ; Select command names, extension subcommands or option names based on
    ; the argument under the cursor. Candidates remain byte-preserving hex.
    (fn complete ((line String) (lead String) (choices (Std.Array String))) (returns String)
      (do
        (let raw (entry_bytes line))
        (let size (Std.Bytes.len raw))
        (let (mut at) (entry_skip_spaces raw 0))
        (let (mut count) 0)
        (let (mut cmd) "")
        (while (< at size)
          (do
            (let start at)
            (while (&& (< at size) (Std.Bool.not (entry_space (entry_chr raw at))))
              (set at (+ at 1)))
            (let word (entry_sub raw start at))
            (if (|| (== (text word) "Telescope") (== (text word) ":Telescope"))
              (set count 1)
              (set count (+ count 1)))
            (if (== count 2) (set cmd word))
            (if (< at size)
              (do
                (set at (entry_skip_spaces raw at))
                (if (== at size) (set count (+ count 1)))))))
        (let (mut extension) false)
        (if (== count 3)
          (for (choice choices)
            (if (== choice (++ "e:" cmd)) (set extension true))))
        (let names (Std.Array.Buf.new))
        (for (choice choices)
          (do
            (let key
              (match (Std.String.split choice (~on ":"))
                (["b" name] (if (<= count 2) name ""))
                (["e" name] (if (<= count 2) name ""))
                (["s" parent name] (if (&& extension (== cmd parent)) name ""))
                (["o" name] (if (&& (> count 2) (Std.Bool.not extension)) name ""))
                (_ "")))
            (if (&& (!= key "") (Std.Bytes.is_hex key) (Std.String.starts_with key (~prefix lead)))
              (Std.Array.Buf.push names key))))
        (Std.String.join (Std.Array.sort (Std.Array.Buf.freeze names)) (~sep ","))))

    ; Catalog output is a sorted sequence of label,index pairs. The caller
    ; keeps the actual functions (and any captured state) on the editor side.
    ; Hex sorting preserves the byte ordering of non-ASCII picker names.
    (fn public_name ((name String)) (returns Bool)
      (&& (!= name "") (Std.Bytes.is_hex name)
          (Std.Bool.not (Std.String.starts_with name (~prefix "5f")))))

    (fn catalog_rows ((choices (Std.Array String))) (returns (Std.Array String))
      (do
        (let names (Std.Array.Buf.new))
        (let (mut index) 0)
        (for (choice choices)
          (do
            (set index (+ index 1))
            (let label
              (match (Std.String.split choice (~on ":"))
                (["b" name]
                  (if (&& (public_name name) (!= (text name) "setup") (!= (text name) "close"))
                    name ""))
                (["s" ext name]
                  (if (&& (!= ext "") (Std.Bytes.is_hex ext) (public_name name))
                    (++ ext (++ "203a20" name)) ""))
                (_ "")))
            (if (!= label "")
              (Std.Array.Buf.push names (++ label (++ "," (Std.Int.to_string index)))))))
        (Std.Array.sort (Std.Array.Buf.freeze names))))

    ; The text framing limit belongs to the old transport, not the native API.
    (fn catalog ((choices (Std.Array String))) (returns String)
      (do
        (let output (Std.String.join (catalog_rows choices) (~sep ";")))
        (if (> (Std.String.raw_byte_len output) 1048500)
          "err\tpicker catalog exceeds worker frame" (++ "ok\t" output))))

    ; Which built-in selectors delegate to Telescope's ordinary edit
    ; action? Menus that run commands, insert text or open another picker
    ; must not move the user to a custom file-selection window.
    (fn edit_policy ((title String)) (returns String)
      (match title
        ("Find files" "edit") ("Find Files" "edit") ("Git files" "edit") ("Git Files" "edit") ("Git status" "edit")
        ("Buffers" "edit") ("Recent files" "edit") ("Oldfiles" "edit") ("Diagnostics" "edit")
        ("Tags" "edit") ("Current Buffer Tags" "edit")
        ("Jumplist" "edit") ("Tag stack" "edit") ("Quickfix" "edit") ("Location list" "edit")
        ("Treesitter Symbols" "jump") ("Live grep" "jump") ("Live Grep" "jump") ("Grep string" "jump")
        ("Current Buffer Fuzzy" "skip") ("Buffer lines" "skip")
        ("Marks" "tag") ("Incoming calls" "tag") ("Outgoing calls" "tag")
        ("lsp_workspace_symbols" "edit") ("lsp_dynamic_workspace_symbols" "edit")
        (_ (if (Std.String.starts_with title (~prefix "lsp_")) "tag"
             (if (Std.String.starts_with title (~prefix "Find Word (")) "jump" "skip")))))

    ; A timer plan gives the host instructions for idle, busy, and expiry.
    ; t = arm, e = emit now, s = store, q = keep first, f = flush, k = replay.
    (fn timer ((name String) (alternate String)) (returns String)
      (match name
        ("throttle_leading" "ok\tte:-:-")
        ("throttle_trailing" (if (== alternate "1") "ok\tts:s:f" "ok\tts:-:f"))
        ("debounce_leading" "ok\tte:t:-")
        ("debounce_trailing" (if (== alternate "1") "ok\ttq:t:k" "ok\tts:ts:f"))
        (_ "err\tunknown timer policy"))))

  (fn command_request ((op String) (fields (Std.Array String))) (returns String)
    (match op
      ("args" (if (entry_valid_fields fields)
        (++ "ok\t" (TelescopeCommand.arguments fields)) "err\tinvalid command argument"))
      ("complete"
        (match fields
          ([line lead (.. choices)]
            (if (&& (Std.Bytes.is_hex line) (Std.Bytes.is_hex lead))
              (++ "ok\t" (TelescopeCommand.complete line lead choices))
              "err\tinvalid completion text"))
          (_ "err\tmissing completion arguments")))
      ("navigation"
        (match fields
          ([title] (if (Std.Bytes.is_hex title)
            (++ "ok\t" (TelescopeCommand.edit_policy (entry_text title))) "err\tinvalid picker title"))
          (_ "err\tinvalid selection window request")))
      ("catalog" (TelescopeCommand.catalog fields))
      ("timer"
        (match fields
          ([name alt] (TelescopeCommand.timer name alt))
          (_ "err\tinvalid timer arguments")))
      (_ "err\tunknown command request"))))
