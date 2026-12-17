; Entry traversal includes the manager's hidden tail. Selection traversal
; intentionally passes just the entry and preserves order of marking.
(in NativePicker
  (add
    (fn collect_entries ((l L) (picker Int) (selected Bool)) (returns Int) (errors :callback)
      (if selected
        (do
          (S.get_field l picker "get_multi_selection")
          (push_value l picker) (S.invoke l 1 1)
          (A.top l))
        (do
          (A.table l 0 0)
          (let entries (A.top l))
          (let manager (S.result l picker "manager"))
          (if (check_table l manager)
            (do
              (S.get_field l manager "iter") (push_value l manager)
              (S.invoke l 1 1)
              (let next (A.top l))
              (let (mut done) false)
              (while (Std.Bool.not done)
                (do
                  (push_value l next) (S.invoke l 0 1)
                  (if (at_bool l -1) (put l entries (+ 1 (length l entries))) (set done true))))))
          (set_top l entries)
          entries)))
    (fn map_entries ((l L) (selected Bool)) (returns Int) (errors :callback)
      (do
        (if (Std.Bool.not (check_callback l 2)) (S.bad l "f: expected function"))
        (let picker (action_picker l))
        (let entries (collect_entries l picker selected))
        (let (mut i) 0)
        (while (< i (length l entries))
          (do
            (set i (+ i 1))
            (push_value l 2) (at l entries i)
            (if (Std.Bool.not selected)
              (do
                (push_int l i)
                (S.get_field l picker "get_row")
                (push_value l picker) (push_int l i) (S.invoke l 2 1)))
            (S.invoke l (if selected 1 3) 0)))
        0))
    (fn infer_action_name ((l L) (info Int)) (returns String) (errors :callback)
      (do
        (let before (A.top l))
        (let source (field_string l info "source"))
        (let n (field_number l info "linedefined"))
        (let (mut name) "<anonymous>")
        (if (&& (Std.String.starts_with source (~prefix "@")) (> n 0) (< n 1000000))
          (do
            (let path (Std.String.replace source (~from "@") (~to "")))
            (PV.field l "fn" "filereadable") (A.push l path)
            (if (&& (A.call l 1 1) (== (at_int l -1) 1))
              (do
                (PV.field l "fn" "readfile") (A.push l path) (A.push l "") (push_int l n)
                (if (&& (A.call l 3 1) (check_table l -1) (>= (length l -1) n))
                  (do
                    (at l -1 n)
                    (set name (TelescopeAction.infer (A.text l -1)))))))))
        (set_top l before)
        name))
    (fn action_description ((l L) (key String) (desc String)) (returns String) (errors :callback)
      (if (Std.String.starts_with desc (~prefix "telescope|"))
        (Std.Bytes.to_utf8_lossy (Std.Bytes.Slice.drop (Std.String.to_bytes desc) (~count 10)))
        (if (Std.String.starts_with desc (~prefix "telescopej|"))
          (do
            (PV.field l "json" "decode")
            (A.push l (Std.Bytes.to_utf8_lossy (Std.Bytes.Slice.drop (Std.String.to_bytes desc) (~count 11))))
            (S.invoke l 1 1)
            (let name (infer_action_name l (A.top l)))
            (A.pop l 1)
            (if (== (Std.String.to_ascii_lowercase key) (Std.String.to_ascii_lowercase name))
              "<anonymous>" name))
          "")))
    (fn registered_mappings ((l L) (prompt Int)) (returns Int) (errors :callback)
      (do
        (A.table l 0 0)
        (let result (A.top l))
        (for (mode ["n" "i"])
          (do
            (api l "buf_get_keymap") (push_int l prompt) (A.push l mode) (S.invoke l 2 1)
            (let maps (A.top l))
            (let (mut i) 0)
            (while (< i (length l maps))
              (do
                (set i (+ i 1))
                (at l maps i)
                (let map (A.top l))
                (let lhs (field_string l map "lhs"))
                (let desc (action_description l lhs (field_string l map "desc")))
                (if (!= desc "")
                  (do
                    (A.table l 0 3)
                    (let row (A.top l))
                    (string_set l row "mode" mode)
                    (string_set l row "keybind" lhs)
                    (string_set l row "desc" desc)
                    (put l result (+ 1 (length l result)))))
                (A.pop l 1)))
            (A.pop l 1)))
        result))
    (fn utils_dispatch ((l L)) (returns Int) (errors :callback)
      (do
        (reserve l 50)
        (match (at_int l -10003)
          (0
            (if (capture l)
              (do
                (A.table l 0 4)
                (bind l "map_entries" 1) (bind l "map_selections" 2)
                (bind l "get_registered_mappings" 3) (bind l "_get_anon_function_name" 4)
                1)
              (failure l "Cannot capture action utilities entry point")))
          (1 (map_entries l false))
          (2 (map_entries l true))
          (3 (do (let result (registered_mappings l (at_int l 1))) 1))
          (4 (do (A.push l (infer_action_name l 1)) 1))
          (_ (failure l "Unknown action utility")))))))
(add
  (module (foreign "C") NativeActionUtilsBridge
    (fn run ((raw Int)) (returns Int) (effects) (errors) (foreign "ship_cb_action_utils_inner")))
  (fn ship_cb_action_utils_inner ((raw Int)) (returns Int)
    (match (NativePicker.utils_dispatch (LuaApi.pointer (Std.Bits.of_int raw)))
      (n n) ((error :callback) -1)))
  (fn luaopen_telescope_actions_utils ((raw Int)) (returns Int)
    (LuaApi.finish raw (NativeActionUtilsBridge.run raw))))
