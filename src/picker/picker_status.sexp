; Prefixes and counters share visual-column accounting but use byte columns
; for Neovim text mutations and extmarks, including wide/multibyte glyphs.
(in NativePicker
  (add
    (fn picker_width ((l L) (text String)) (returns Int) (errors :callback)
      (do
        (PV.field l "fn" "strdisplaywidth") (A.push l text) (S.invoke l 1 1)
        (let value (at_int l -1)) (A.pop l 1) value))
    (fn result_prefix ((l L) (selected Bool) (marked Bool)) (returns String) (errors :callback)
      (do
        (let original (field_string l 1 (if selected "selection_caret" "entry_prefix")))
        (if (Std.Bool.not marked) original
          (do
            (A.get_field l 1 "multi_icon")
            (let enabled (== (A.type_at l -1) 4))
            (let icon (A.text l -1))
            (A.pop l 1)
            (if (|| (Std.Bool.not enabled) (== icon "")) original
              (do
                (let remaining (- (picker_width l original) (picker_width l icon)))
                (if (<= remaining 0) icon
                  (do
                    (loader_fn l "telescope.pickers.entry_display" "truncate")
                    (A.push l original) (push_int l remaining) (A.push l "")
                    (S.invoke l 3 1)
                    (let left (A.text l -1)) (A.pop l 1)
                    (++ left icon)))))))))
    (fn update_prefix ((l L)) (returns Int) (errors :callback)
      (do
        (let row (at_int l 3))
        (let i (index_for l row))
        (let buf (int_field l 1 "_owned_results_bufnr"))
        (if (|| (< i 1) (> i (snapshot_count l)) (Std.Bool.not (alive_id l "buf" buf))) 0
          (do
            (let records (S.result l 1 "_displays"))
            (at l records i)
            (let record (A.top l))
            (let entry (S.result l 1 "_selection_entry"))
            (let marked (picker_marked l 2))
            (let prefix (result_prefix l (equal l 2 entry) marked))
            (api l "buf_set_text") (push_int l buf)
            (push_int l row) (push_int l 0) (push_int l row)
            (push_int l (int_field l record "offset"))
            (A.table l 1 0) (A.push l prefix) (put l -2 1)
            (S.invoke l 6 0)
            (set_number l record "offset" (Std.String.raw_byte_len prefix))
            (bool_set l record "marked" marked)
            (A.push l prefix) 1))))
    (fn counter_text ((l L)) (returns Int) (errors :callback)
      (do
        (set_top l 2)
        (let incomplete (&& (check_table l 2) (Std.Bool.not (bool_field l 2 "completed"))))
        (let loading (if incomplete "*" ""))
        (let stats (S.result l 1 "stats"))
        (let total (field_number l stats "processed"))
        (let showing (- total (field_number l stats "filtered")))
        (S.get_field l 1 "get_multi_selection") (push_value l 1) (S.invoke l 1 1)
        (let multi (length l -1)) (A.pop l 1)
        (let prefix (if (== multi 0) "" (++ (Std.Int.to_string multi) " / ")))
        (let content (if (&& (== total 0) (== showing 0)) loading
          (++ loading (++ " " (++ prefix (++ (Std.Int.to_string showing) (++ " / " (Std.Int.to_string total))))))))
        (let win (int_field l 1 "prompt_win"))
        (let visible (if (alive_id l "win" win)
          (do
            (api l "win_get_width") (push_int l win) (S.invoke l 1 1)
            (let width (at_int l -1)) (A.pop l 1)
            (api l "win_get_cursor") (push_int l win) (S.invoke l 1 1)
            (at l -1 2) (let current_col (at_int l -1)) (A.pop l 2)
            (let label (field_string l 1 "prompt_prefix"))
            (let bytes (Std.String.raw_byte_len label))
            ; A static finder may finish before the cursor moves past the
            ; editing prefix. Reserve its width during the initial paint.
            (let normal (== (field_string l 1 "initial_mode") "normal"))
            (let edge (if (&& normal (> bytes 0)) (- bytes 1) bytes))
            (let col (if (< current_col edge) edge current_col))
            (let view (picker_width l label))
            (let shift (if (== view bytes) 0 view))
            (>= (+ (- width col) shift) (Std.String.raw_byte_len content))) true))
        (A.push l (if visible content "")) 1))
    (fn counter_refresh ((l L) (win Int) (buf Int) (opts Int)) (returns Unit) (errors :callback)
      (if (&& (Std.Bool.not (bool_field l 1 "closed")) (alive_id l "buf" buf) (alive_id l "win" win))
        (do
          (let before (A.top l))
          (S.get_field l 1 "get_status_text")
          (if (check_callback l -1)
            (do
              (push_value l 1)
              (if (> opts 0) (push_value l opts)
                (do (A.table l 0 1) (bool_set l (A.top l) "completed" (bool_field l 1 "_complete"))))
              (S.invoke l 2 1)
              (let text (A.top l))
              (if (&& (== (A.type_at l text) 4) (alive_id l "buf" buf))
                (do
                  (let ns (ns_clear l buf "telescope_prompt"))
                  (let style (extmark_base l buf ns 0 0))
                  (A.table l 1 0) (A.table l 2 0)
                  (push_value l text) (put l -2 1)
                  (A.push l "TelescopePromptCounter") (put l -2 2) (put l -2 1)
                  (A.set_field l style "virt_text")
                  (set_text l style "virt_text_pos" "right_align")
                  (S.invoke l 5 0)
                  (bump l "status" 1)))))
          (set_top l before))))
    (fn counter_make ((l L)) (returns Int)
      (do
        (nested l 65)
        (push_value l 1) (push_value l 2) (push_value l 3)
        (finish_closure l 3) 1))
    (fn counter_call ((l L)) (returns Int) (errors :callback)
      (do
        (set_top l 1)
        (picker_prepend l)
        (counter_refresh l (at_int l -10007) (at_int l -10008) 2)
        0))))

; Bind the same callback bodies that instances use without recursively
; requiring telescope.pickers while telescope.config initializes its values.
(in NativePicker
  (add
    (fn seed_callbacks ((l L) (values Int)) (returns Unit)
      (do
        (let dest (LuaApi.absolute l values))
        (let loader (A.callback l "luaopen_telescope_pickers"))
        (if (!= (Std.Foreign.C.VoidPtr.to_bits loader) 0x0)
          (for (op [42 63 83])
            (do
              (push_int l op)
              (A.Raw.lua_pushcclosure l loader (A.c 0))
              (A.Raw.lua_pushnil l)
              (A.Raw.lua_pushcclosure l loader (A.c 3))
              (A.set_field l dest (match op
                (42 "tiebreak") (63 "get_status_text") (_ "get_selection_window"))))))))))
