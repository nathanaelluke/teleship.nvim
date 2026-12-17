; Extension-facing Picker methods. The common finder path accumulates a
; ranked snapshot and paints it once per frame; these methods also permit a
; custom manager or extension to drive individual entries and completions.
(in NativePicker
  (add
    (fn picker_count ((l L)) (returns Int) (errors :callback)
      (do
        (let manager (S.result l 1 "manager"))
        (let n (if (check_table l manager)
          (do
            (S.get_field l manager "num_results") (push_value l manager) (S.invoke l 1 1)
            (let count (at_int l -1)) (A.pop l 1) count) 0))
        (A.pop l 1) n))
    (fn can_select ((l L) (row Int)) (returns Bool) (errors :callback)
      (do
        (let count (picker_count l))
        (let h (int_field l 1 "max_results"))
        (if (ascending l) (&& (<= row count) (< row h))
          (&& (>= row 0) (<= row h) (>= row (- h count))))))
    (fn clear_extra ((l L) (buf Int)) (returns Unit) (errors :callback)
      (if (&& (bool_field l 1 "manager") (alive_id l "buf" buf))
        (do
          (let asc (ascending l))
          (let h (int_field l 1 "max_results"))
          (let count (picker_count l))
          (let edge (if asc (if (< count h) count h) (- h count)))
          (if (|| asc (> edge 0))
            (do
              (api l "buf_set_lines") (push_int l buf)
              (push_int l (if asc edge 0)) (push_int l (if asc -1 edge)) (A.boolean l false)
              (A.table l (if asc 0 edge) 0)
              (if (Std.Bool.not asc)
                (do
                  (let (mut i) 0)
                  (while (< i edge)
                    (do (set i (+ i 1)) (A.push l "") (put l -2 i)))))
              (S.invoke l 5 0))))))
    (fn clear_picker_highlights ((l L)) (returns Int) (errors :callback)
      (do
        (let buf (int_field l 1 "_owned_results_bufnr"))
        (if (alive_id l "buf" buf)
          (do
            (picker_method l "highlighter" "clear_display" [])
            (let ignored (ns_clear l buf "telescope_matching"))
            ()))
        0))
    (fn single_highlight ((l L)) (returns Int) (errors :callback)
      (do
        (let buf (at_int l 2))
        (let row (at_int l 5))
        (let sorter (S.result l 1 "sorter"))
        (S.get_field l sorter "highlighter")
        (if (&& (check_callback l -1) (alive_id l "buf" buf))
          (do
            (push_value l sorter) (push_value l 3) (push_value l 4)
            (S.invoke l 3 1)
            (let spans (A.top l))
            (if (check_table l spans)
              (do
                (api l "create_namespace") (A.push l "telescope_matching") (S.invoke l 1 1)
                (let ns (at_int l -1)) (A.pop l 1)
                (A.table l 3 0) (push_value l spans) (put l -2 3)
                (draw_spans l buf ns row 0 (A.top l))))
            (row_entry l row)
            (A.boolean l (&& (check_table l -1) (picker_marked l (A.top l))))
            (picker_method l "highlighter" "hi_multiselect" [5 (A.top l)])))
        0))
    (fn add_snapshot_item ((l L) (items Int) (index Int) (item Int) (insert Bool)) (returns Unit) (errors :callback)
      (do
        (if (&& insert (<= index (+ 1 (length l items))))
          (do
            (A.get_field l -10002 "table") (A.get_field l -1 "insert") (erase l -2)
            (push_value l items) (push_int l index) (push_value l item) (S.invoke l 3 0))
          (do (push_value l item) (put l items index)))
        (let cap (int_field l 1 "max_results"))
        (if (> (length l items) cap) (do (A.Raw.lua_pushnil l) (put l items (+ 1 cap))))))
    (fn entry_adder ((l L)) (returns Int) (errors :callback)
      (do
        (set_top l 5)
        (let i (at_int l 2))
        (if (&& (check_table l 3) (> i 0) (<= i (int_field l 1 "max_results"))
              (alive_id l "buf" (int_field l 1 "_owned_results_bufnr")))
          (do
            (for (name ["_visible" "_displays"])
              (if (Std.Bool.not (bool_field l 1 name)) (do (A.table l 0 0) (A.set_field l 1 name))))
            (let rows (S.result l 1 "_visible"))
            (let displays (S.result l 1 "_displays"))
            (if (<= i (+ (length l rows) 1))
              (do
                (let previous (selected_row l))
                (let old_index (index_for l previous))
                (if (&& (at_bool l 5) (has l 1 "_selection_row") (>= old_index i))
                  (set_number l 1 "_selection_row" (row_for l (+ 1 old_index))))
                (display_record l 3)
                (let rec (A.top l))
                (add_snapshot_item l rows i 3 (at_bool l 5))
                (add_snapshot_item l displays i rec (at_bool l 5))
                (bump l "displayed" 1)
                (render_rows l)))))
        0))
    (fn public_factory ((l L) (complete Bool)) (returns Int) (errors :callback)
      (do
        (set_top l 5)
        (if complete (PV.vim l "schedule_wrap"))
        (nested l (if complete 76 75))
        (push_value l 1)
        (if complete (push_int l (int_field l 1 "_find_id")) (push_value l 2))
        (push_value l (if complete 4 3))
        (push_value l (if complete 5 4))
        (finish_closure l 4)
        (if complete (S.invoke l 1 1))
        1))
    (fn public_callback ((l L) (op Int)) (returns Int) (errors :callback)
      (do
        (picker_prepend l)
        (if (|| (bool_field l 1 "closed") (!= (at_int l -10007) (int_field l 1 "_find_id")))
          (do (A.boolean l true) 1)
          (do
            (match op
              (75
                (if (entry_allowed l 2)
                  (do
                    (bump l "processed" 1)
                    (let sorter (S.result l 1 "sorter"))
                    (S.get_field l sorter "score") (push_value l sorter)
                    (push_value l -10008) (push_value l 2)
                    (for (code [77 78])
                      (do
                        (nested l code)
                        (for (source [-10006 -10007 -10008 -10009]) (push_value l source))
                        (finish_closure l 4)))
                    (S.invoke l 5 0))))
              (77
                (do
                  (let manager (S.result l 1 "manager"))
                  (S.get_field l manager "add_entry") (push_value l manager)
                  (push_value l 1) (push_value l 2) (push_value l 3) (push_value l -10008)
                  (S.invoke l 5 0)))
              (78 (bump l "filtered" 1))
              (_ (if (bool_field l 1 "manager")
                (do (bool_set l 1 "_complete" true) (draw_results l (generation l))))))
            (if (&& (|| (== op 76) (== op 77)) (check_callback l -10009))
              (do
                (push_value l -10009) (A.table l 0 1)
                (bool_set l (A.top l) "completed" (== op 76))
                (S.invoke l 1 0)))
            (if (&& (== op 76) (bool_field l 1 "manager"))
              (do (picker_method l "sorter" "_finish" [-10008]) (notify_complete l (generation l))))
            0))))
    (fn public_resume ((l L)) (returns Int) (errors :callback)
      (do
        (let policy (S.result l 1 "cache_picker"))
        (if (&& (check_table l policy) (bool_field l 1 "manager"))
          (do
            (bool_set l policy "is_cached" false)
            (A.get_field l policy "cached_prompt") (A.get_field l 1 "default_text")
            (if (equal l -1 -2)
              (do
                (let i (if (has l policy "selection_row") (index_for l (int_field l policy "selection_row")) 0))
                (draw_results l (generation l) (~resume_index i)))
              (do (write_prompt l (A.top l)) (picker_query l)))
            (if (Std.Bool.not (bool_field l 1 "closed")) (user_event l "TelescopeResumePost"))))
        0))))
