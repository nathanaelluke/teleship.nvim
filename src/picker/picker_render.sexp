; A row number is a zero-based results-buffer position. An entry index is
; one-based and always best-first, irrespective of visual sorting direction.
(in NativePicker
  (add
    (fn ascending ((l L)) (returns Bool) (errors :callback)
      (== (field_string l 1 "sorting_strategy") "ascending"))
    (fn row_for ((l L) (i Int)) (returns Int) (errors :callback)
      (if (ascending l) (- i 1) (- (int_field l 1 "max_results") i)))
    (fn index_for ((l L) (row Int)) (returns Int) (errors :callback)
      (if (ascending l) (+ row 1) (- (int_field l 1 "max_results") row)))
    (fn bump ((l L) (key String) (delta Int)) (returns Unit)
      (do
        (A.get_field l 1 "stats")
        (if (check_table l -1)
          (set_number l (A.top l) key (+ delta (int_field l -1 key))))
        (A.pop l 1)))
    ; Unlike explicit move_selection, the row strategy keeps the
    ; nearest surviving row when a query shortens the result set.
    (fn clamp_preserved_row ((l L) (row Int) (count Int)) (returns Int) (errors :callback)
      (if (ascending l)
        (if (>= row count) (- count 1) row)
        (do
          (let first (- (int_field l 1 "max_results") count))
          (if (< row first) first row))))
    (fn selected_row ((l L)) (returns Int) (errors :callback)
      (if (has l 1 "_selection_row")
        (do
          (let row (int_field l 1 "_selection_row"))
          (if (== (field_string l 1 "selection_strategy") "row")
            (clamp_preserved_row l row (snapshot_count l)) row))
        (row_for l 1)))
    (fn snapshot_count ((l L)) (returns Int)
      (do
        (A.get_field l 1 "_visible")
        (let n (if (check_table l -1) (length l -1) 0))
        (A.pop l 1)
        n))
    (fn row_entry ((l L) (row Int)) (returns Unit) (errors :callback)
      (do
        (let i (index_for l row))
        (A.get_field l 1 "_visible")
        ; A row number from an external extension is not a C int until
        ; we have checked that it actually names part of the visible list.
        (if (&& (check_table l -1) (>= i 1) (<= i (length l -1)))
          (do (at l -1 i) (erase l -2))
          (do (A.pop l 1) (A.Raw.lua_pushnil l)))))
    (fn picker_marked ((l L) (entry Int)) (returns Bool)
      (do
        (A.get_field l 1 "_multi")
        (mark_entries l -1)
        (push_value l entry)
        (key_get l -2)
        (let marked (at_bool l -1))
        (A.pop l 3)
        marked))
    (fn picker_preview ((l L)) (returns Unit) (errors :callback)
      (if (&& (Std.Bool.not (bool_field l 1 "closed")) (bool_field l 1 "previewer")
              (alive_id l "win" (int_field l 1 "preview_win")))
        (do
          (let start (A.top l))
          (let preview (S.result l 1 "previewer"))
          (let entry (S.result l 1 "_selection_entry"))
          (let status (S.result l 1 "status"))
          (let token (generation l))
          ; nil is a public signal to clear the preview, not an instruction
          ; to leave the last selected file onscreen for an empty query.
          (bump l "previewed" 1)
          (method_if l preview "preview" [entry status])
          (if (&& (current l token) (Std.Bool.not (bool_field l 1 "fix_preview_title"))
                (do
                  (A.get_field l 1 "_selection_entry") (A.get_field l 1 "previewer")
                  (let same (&& (equal l -2 entry) (equal l -1 preview)))
                  (A.pop l 2)
                  same))
            (do
              (S.get_field l preview "title")
              (if (check_callback l -1)
                (do
                  (push_value l preview) (push_value l entry)
                  (dynamic_title l 1)
                  (S.invoke l 3 1)
                  (if (&& (current l token) (== (A.type_at l -1) 4)
                        (!= (A.text l -1) (field_string l 1 "preview_title")))
                    (do
                      (let title (A.top l))
                      (let layout (S.result l status "layout"))
                      (let pane (S.result l layout "preview"))
                      (let border (S.result l pane "border"))
                      (assign l 1 "preview_title" title)
                      (method_if l border "change_title" [title])))))))
          (set_top l start))))
    (fn ns_clear ((l L) (buf Int) (name String)) (returns Int) (errors :callback)
      (do
        (api l "create_namespace") (A.push l name) (S.invoke l 1 1)
        (let ns (at_int l -1)) (A.pop l 1)
        (api l "buf_clear_namespace") (push_int l buf) (push_int l ns)
        (push_int l 0) (push_int l -1) (S.invoke l 4 0)
        ns))
    (fn extmark_base ((l L) (buf Int) (ns Int) (row Int) (col Int)) (returns Int)
      (do
        (api l "buf_set_extmark")
        (push_int l buf) (push_int l ns) (push_int l row) (push_int l col)
        (A.table l 0 5)
        (bool_set l (A.top l) "strict" false)
        (A.top l)))
    (fn emphasize ((l L) (buf Int) (ns Int) (row Int) (start Int) (end Int)
          (group String) (priority Int)) (returns Unit)
      (if (&& (>= start 0) (> end start) (!= group ""))
        (do
          (let style (extmark_base l buf ns row start))
          (set_number l style "end_col" end)
          (set_number l style "priority" priority)
          (string_set l style "hl_group" group)
          (if (Std.Bool.not (A.call l 5 0)) (A.pop l 1)))))
    (fn prompt_icon ((l L)) (returns Unit) (errors :callback)
      (do
        (let buf (int_field l 1 "_owned_prompt_bufnr"))
        (if (alive_id l "buf" buf)
          (do
            (let ns (ns_clear l buf "telescope_prompt_prefix"))
            (let prefix (field_string l 1 "prompt_prefix"))
            (let group (field_string l 1 "_current_prefix_hl_group"))
            (emphasize l buf ns 0 0 (Std.String.raw_byte_len prefix)
              (if (== group "") "TelescopePromptPrefix" group) 100)))))
    ; Cache the inserted text and display highlights independently of
    ; the selected row's dynamic sorter highlights.
    (fn display_record ((l L) (entry Int)) (returns Unit) (errors :callback)
      (do
        (A.table l 3 0)
        (let record (A.top l))
        (S.get_field l entry "display")
        (if (check_callback l -1)
          (do
            (bump l "display_fn" 1)
            (push_value l entry) (push_value l 1)
            (S.invoke l 2 2)
            (put l record 2)))
        (for (key ["ordinal" "value"])
          (if (Std.Bool.not (at_bool l -1)) (do (A.pop l 1) (S.get_field l entry key))))
        (if (Std.Bool.not (at_bool l -1)) (do (A.pop l 1) (A.push l "")))
        (let source (A.top l))
        (A.get_field l -10002 "string") (A.get_field l -1 "gsub") (erase l -2)
        (A.get_field l -10002 "tostring") (push_value l source) (S.invoke l 1 1)
        (A.push l "[\r\n]") (A.push l " ") (S.invoke l 3 1)
        (put l record 1)
        (let sorter (S.result l 1 "sorter"))
        (S.get_field l sorter "highlighter")
        ; Sorters see actual display text including the entry prefix. This
        ; changes which duplicate character the fuzzy matcher highlights.
        (if (check_callback l -1)
          (do
            (push_value l sorter) (A.get_field l 1 "_prompt")
            (A.get_field l 1 "entry_prefix")
            (set_number l record "match_prefix" (length l -1))
            (at l record 1) (A.concat l (A.c 2))
            (S.invoke l 3 1)
            (put l record 3)))
        (set_top l record)))
    ; Stock adds each entry's display once, when the manager inserts it.
    ; Redraws here reuse that record until the manager, prompt or prefix
    ; changes. Selection resolves the chosen entry again below.
    (fn display_cached ((l L) (entry Int)) (returns Unit) (errors :callback)
      (do
        (let manager (S.result l 1 "manager"))
        (A.get_field l 1 "_prompt")
        (let prompt (A.top l))
        (A.get_field l 1 "entry_prefix")
        (let prefix (A.top l))
        (A.get_field l 1 "_display_cache")
        (let (mut cache) (A.top l))
        (if (|| (Std.Bool.not (check_table l cache))
                (do (A.get_field l cache "manager") (let same (equal l -1 manager)) (A.pop l 1) (Std.Bool.not same))
                (do (A.get_field l cache "prompt") (let same (equal l -1 prompt)) (A.pop l 1) (Std.Bool.not same))
                (do (A.get_field l cache "prefix") (let same (equal l -1 prefix)) (A.pop l 1) (Std.Bool.not same)))
          (do
            (A.pop l 1)
            (A.table l 0 4)
            (set cache (A.top l))
            (assign l cache "manager" manager)
            (assign l cache "prompt" prompt)
            (assign l cache "prefix" prefix)
            (assign l 1 "_display_cache" cache)))
        (push_value l entry)
        (key_get l cache)
        (if (check_table l -1)
          (do (A.Raw.lua_replace l (A.c manager)) (set_top l manager))
          (do
            (A.pop l 1)
            (display_record l entry)
            (push_value l entry) (push_value l -2) (key_set l cache)
            (A.Raw.lua_replace l (A.c manager))
            (set_top l manager)))))
    ; Printable ASCII, or the end of the line. A range between two of these
    ; needs no help from Neovim to find its character boundaries.
    (fn plain_edge ((line Std.Bytes) (at Int)) (returns Bool)
      (if (== at (Std.Bytes.len line)) true
        (do
          (let c (Std.Byte.to_int (Std.Bytes.at line at)))
          (&& (>= c 32) (< c 127)))))
    ; The sorter returns byte offsets. Neovim resolves their endpoints
    ; using its screen text rules, including combining marks and ZWJ emoji.
    ; Stock inserts matches before replacing the selected row's prefix.
    ; Preserve the same gravity for spans that touched the replaced text.
    (fn sorter_emphasize ((l L) (buf Int) (ns Int) (row Int)
          (start Int) (end Int) (group String) (before Int) (after Int)
          (replaced Bool) (line Std.Bytes)) (returns Unit) (errors :callback)
      (do
        (let shift (- after before))
        (let first (if (&& replaced (< start before)) after (+ start shift)))
        (if (&& replaced (<= end before))
          (do
            (let style (extmark_base l buf ns row first))
            (set_number l style "end_col" 0)
            (set_number l style "priority" 200)
            (string_set l style "hl_group" group)
            (S.invoke l 5 0))
          (if (&& (>= first 0) (> (+ end shift) first) (<= (+ end shift) (Std.Bytes.len line))
                  (plain_edge line first) (plain_edge line (+ end shift)))
            (emphasize l buf ns row first (+ end shift) group 200)
            (match (TelescopeHighlights.range l buf ns row first (+ end shift) group)
              (_ ())
              ((error (:preview msg)) (S.bad l msg)))))))
    (fn draw_spans ((l L) (buf Int) (ns Int) (row Int) (offset Int) (record Int) (?matchspace Int (= 0)) (?replaced Bool (= false)) (?line Std.Bytes (= (Std.String.to_bytes ""))))
        (returns Unit) (errors :callback)
      (for (mode [2 3])
        (do
          (at l record mode)
          (let styles (A.top l))
          (if (check_table l styles)
            (do
              (if (&& (== mode 3) (> (length l styles) 0)) (bump l "highlights" (length l styles)))
              (let (mut i) 0)
              (while (< i (length l styles))
                (do
                  (set i (+ i 1))
                  (at l styles i)
                  (let style (A.top l))
                  (if (== mode 2)
                    (if (check_table l style)
                      (do
                        (at l style 1)
                        (if (check_table l -1)
                          (do
                            (at l -1 1) (at l -2 2) (at l style 2)
                            (emphasize l buf ns row (+ offset (at_int l -3)) (+ offset (at_int l -2))
                              (A.text l -1) 200)))))
                    (do
                      (let match_ns (if (> matchspace 0) matchspace ns))
                      (let original (int_field l record "match_prefix"))
                      (if (check_table l style)
                        (do
                          (let start (field_number l style "start"))
                          (let end (if (has l style "finish") (field_number l style "finish") start))
                          (let group (field_string l style "highlight"))
                          (sorter_emphasize l buf match_ns row (- start 1) end
                            (if (== group "") "TelescopeMatching" group) original offset replaced line))
                        (if (== (A.type_at l style) 3)
                          (do
                            (let pos (at_int l style))
                            (sorter_emphasize l buf match_ns row (- pos 1) pos "TelescopeMatching"
                              original offset replaced line))
                          (S.bad l "Invalid higlighter fn")))))
                  (set_top l styles)))))
          (A.pop l 1))))
    (fn ns_clear_row ((l L) (buf Int) (name String) (row Int)) (returns Int) (errors :callback)
      (do
        (api l "create_namespace") (A.push l name) (S.invoke l 1 1)
        (let ns (at_int l -1)) (A.pop l 1)
        (api l "buf_clear_namespace") (push_int l buf) (push_int l ns)
        (push_int l row) (push_int l (+ row 1)) (S.invoke l 4 0)
        ns))
    (fn render_rows ((l L)) (returns Unit) (errors :callback)
      (render_some l false -1 -1))
    ; Redraw only rows ra and rb (partial), or every row. A selection move
    ; that keeps the same visible rows only changes the two rows involved.
    (fn render_some ((l L) (partial Bool) (ra Int) (rb Int) (?selecting Bool (= false))) (returns Unit) (errors :callback)
      (do
        (let initial (A.top l))
        (let buf (int_field l 1 "_owned_results_bufnr"))
        (let win (int_field l 1 "results_win"))
        (let h (int_field l 1 "max_results"))
        (let visible (S.result l 1 "_visible"))
        (let displays (S.result l 1 "_displays"))
        (if (&& (check_table l visible) (check_table l displays)
              (alive_id l "buf" buf) (alive_id l "win" win))
          (do
            (let sel (if (has l 1 "_selection_row") (int_field l 1 "_selection_row") -1))
            (let asc (ascending l))
            ; Descending rows stay bottom-aligned in a virtual buffer.
            ; Ascending results truncate unused lines instead of blank padding.
            (let extent (if asc (length l visible) h))
            (A.table l extent 0)
            (let lines (A.top l))
            (let (mut y) 0)
            (while (< y extent)
              (do
                (let i (if asc (+ y 1) (- h y)))
                (if (&& partial (!= y ra) (!= y rb)) (do (A.push l "") (put l lines (+ y 1)))
                (if (<= i (length l visible))
                  (do
                    (at l displays i) (let rec (A.top l))
                    (at l visible i)
                    (let marked (picker_marked l (A.top l)))
                    (A.pop l 1)
                    (A.push l (result_prefix l (== sel y) marked))
                    (set_number l rec "offset" (length l -1))
                    (bool_set l rec "marked" marked)
                    (at l rec 1)
                    (A.concat l (A.c 2))
                    (put l lines (+ y 1)) (A.pop l 1))
                  (do (A.push l "") (put l lines (+ y 1)))))
                (set y (+ y 1))))
            (if partial
              (for (r (if (== ra rb) [ra] [ra rb]))
                (if (&& (>= r 0) (< r extent))
                  (do
                    (api l "buf_set_lines") (push_int l buf) (push_int l r) (push_int l (+ r 1))
                    (A.boolean l false) (A.table l 1 0) (at l lines (+ r 1)) (put l -2 1)
                    (S.invoke l 5 0)
                    (for (name ["telescope_entry" "telescope_matching" "telescope_selection" "telescope_multiselection"])
                      (do (let ignored (ns_clear_row l buf name r)) ())))))
              (do
                (buffer_lines l buf lines)
                (for (name ["telescope_entry" "telescope_matching" "telescope_selection" "telescope_multiselection"])
                  (do (let ignored (ns_clear l buf name)) ()))))
            (api l "create_namespace") (A.push l "telescope_entry") (S.invoke l 1 1)
            (let ns (at_int l -1)) (A.pop l 1)
            (api l "create_namespace") (A.push l "telescope_matching") (S.invoke l 1 1)
            (let matchspace (at_int l -1)) (A.pop l 1)
            (let (mut i) 0)
            (while (< i (length l visible))
              (do
                (set i (+ i 1))
                (let row (if asc (- i 1) (- h i)))
                (if (|| (Std.Bool.not partial) (== row ra) (== row rb)) (do
                (at l displays i)
                (let rec (A.top l))
                (let offset (int_field l rec "offset"))
                (let marked (bool_field l rec "marked"))
                (if (|| marked (== sel row))
                  (do
                    (push_int l row)
                    (let line (A.top l))
                    (if (== sel row)
                      (do
                        (A.get_field l -10002 "string") (A.get_field l -1 "match") (erase l -2)
                        (A.push l (result_prefix l true marked)) (A.push l "(.*%S)")
                        (S.invoke l 2 1)
                        (picker_method l "highlighter" "hi_selection" [line (A.top l)])
                        (A.pop l 1)
                        (move_cursor l win (+ 1 row) 0)))
                    (if marked
                      (do (A.boolean l true)
                        (picker_method l "highlighter" "hi_multiselect" [line (A.top l)])
                        (A.pop l 1)))
                    (A.pop l 1)))
                (at l lines (+ row 1))
                (let line (A.bytes l -1))
                (A.pop l 1)
                (draw_spans l buf ns row offset rec (~matchspace matchspace)
                  (~replaced (|| marked (== sel row))) (~line line))
                (if (== sel row)
                  (do
                    (push_int l row) (let line (A.top l))
                    (A.get_field l 1 "_prompt")
                    ; Picker:set_selection resolves the entry again for hi_sorter.
                    ; A dynamic display can change after insertion in the manager.
                    (if selecting
                      (do
                        (loader_fn l "telescope.pickers.entry_display" "resolve")
                        (push_value l 1) (at l visible i)
                        (if (&& (A.call l 2 1) (== (A.type_at l -1) 4))
                          (do
                            (A.push l (result_prefix l true marked))
                            (A.Raw.lua_insert l (A.c -2))
                            (A.concat l (A.c 2)))
                          (do (A.pop l 1) (at l lines (+ 1 row)))))
                      (at l lines (+ 1 row)))
                    (picker_method l "highlighter" "hi_sorter" [line (+ line 1) (+ line 2)])
                    (A.pop l 3)))
                (A.pop l 1)) ())))
            (assign l 1 "_rendered_visible" visible)
            (set_number l 1 "_rendered_sel" sel)
            (set_number l 1 "_rendered_h" h)))
        (set_top l initial)
        (counter_refresh l (int_field l 1 "prompt_win") (int_field l 1 "_owned_prompt_bufnr") 0)))
    (fn select_row ((l L) (row Int) (reset Bool)) (returns Unit) (errors :callback)
      (do
        (let token (generation l))
        (let old (S.result l 1 "_selection_entry"))
        (let count (snapshot_count l))
        (let h (int_field l 1 "max_results"))
        (let cycle (== (field_string l 1 "scroll_strategy") "cycle"))
        (if (|| reset (== count 0))
          (do
            ; A temporarily empty query invalidates the entry, not the
            ; prior row. Follow/row use it when the next results arrive.
            (if reset (clear l 1 "_selection_row"))
            (clear l 1 "_selection_entry")
            (A.Raw.lua_pushnil l))
          (do
            (let target (scroll_row cycle (ascending l) h count row))
            (row_entry l target)
            (apply_location l (A.top l))
            (set_number l 1 "_selection_row" target)
            (assign l 1 "_selection_entry" (A.top l))))
        (global_write l "selected_entry" (A.top l))
        (let changed (Std.Bool.not (equal l old (A.top l))))
        (A.pop l 2)
        (A.get_field l 1 "_visible") (A.get_field l 1 "_rendered_visible")
        (let same (&& (check_table l -1) (equal l -1 -2) (has l 1 "_rendered_sel")
                      (== (int_field l 1 "_rendered_h") h)))
        (A.pop l 2)
        (render_some l same (int_field l 1 "_rendered_sel")
          (if (has l 1 "_selection_row") (int_field l 1 "_selection_row") -1)
          (~selecting true))
        (if changed
          (do
            (A.get_field l 1 "on_selection_changed")
            (if (check_callback l -1)
              (do (push_value l 1) (A.get_field l 1 "_selection_entry") (S.invoke l 2 0))
              (A.pop l 1))))
        (if (current l token) (picker_preview l))))
    ; Build the cached rows that draw_results will need, for up to 3 ms. False
    ; when there are more to do.
    (fn warm_displays ((l L) (token Int)) (returns Bool) (errors :callback)
      (do
        (let before (A.top l))
        (PV.field l "uv" "hrtime")
        (S.invoke l 0 1)
        (let began (at_int l -1))
        (A.pop l 1)
        (let manager (S.result l 1 "manager"))
        (let height (int_field l 1 "max_results"))
        (A.get_field l manager "iter") (push_value l manager) (S.invoke l 1 1)
        (let next (A.top l))
        (let (mut row) 0)
        (let (mut late) false)
        (while (&& (< row height) (Std.Bool.not late) (current l token))
          (do
            (push_value l next) (S.invoke l 0 1)
            (if (check_table l -1)
              (do
                (display_cached l (A.top l))
                (set row (+ row 1))
                (if (== (Std.Int.remainder row 8) 0)
                  (do
                    (PV.field l "uv" "hrtime") (S.invoke l 0 1)
                    (set late (> (- (at_int l -1) began) 3000000)))))
              (set row height))
            (set_top l next)))
        (set_top l before)
        (Std.Bool.not late)))
    (fn draw_results ((l L) (token Int) (?preserve Bool (= false)) (?resume_index Int (= 0))) (returns Unit) (errors :callback)
      (do
        (let before (A.top l))
        (let manager (S.result l 1 "manager"))
        (let height (int_field l 1 "max_results"))
        (let old (S.result l 1 "_selection_entry"))
        (let configured (field_string l 1 "selection_strategy"))
        (let strategy (if (&& preserve (!= configured "none")) "follow" configured))
        (let previous (if (has l 1 "_selection_row") (int_field l 1 "_selection_row") -1))
        (let start (int_field l 1 "default_selection_index"))
        (let initial (row_for l (if (has l 1 "default_selection_index") start 1)))
        (let best (row_for l 1))
        (let (mut follow) -1)
        (A.table l height 0)
        (let visible (A.top l))
        (A.table l height 0)
        (let displays (A.top l))
        (A.get_field l manager "iter") (push_value l manager) (S.invoke l 1 1)
        (let next (A.top l))
        (let (mut done) false)
        (while (&& (Std.Bool.not done) (< (length l visible) height) (current l token))
          (do
            (push_value l next) (S.invoke l 0 1)
            (let entry (A.top l))
            (if (check_table l entry)
              (do
                (let i (+ 1 (length l visible)))
                (if (equal l old entry) (set follow (row_for l i)))
                (display_cached l entry)
                (put l displays i)
                (put l visible i))
              (do (A.pop l 1) (set done true)))))
        (if (current l token)
          (do
            (let visible_count (length l visible))
            (let stats (S.result l 1 "stats"))
            (if (< (int_field l stats "displayed") visible_count)
              (set_number l stats "displayed" visible_count))
            (A.pop l 1)
            (let target (match strategy
              ("row" (if (< previous 0) initial (clamp_preserved_row l previous visible_count)))
              ("follow" (if (< previous 0) initial (if (< follow 0) best follow)))
              ("closest" (if (== (field_string l 1 "_query_text") "") initial best))
              (_ initial)))
            (assign l 1 "_visible" visible)
            (assign l 1 "_displays" displays)
            (set_top l before)
            ; select_row already applies the configured scroller. Clamping here
            ; first would turn cycle into limit when a filter shortens the list.
            (select_row l (if (> resume_index 0) (row_for l resume_index) target)
              (== strategy "none"))))
        (set_top l before)))))
