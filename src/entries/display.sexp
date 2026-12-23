; telescope.pickers.entry_display. Columns are aligned by terminal cells;
; all positions in highlight arrays are byte offsets in the resulting label.
(add
  (fn em_plain ((s Std.Bytes)) (returns Bool)
    (do
      (let (mut i) 0)
      (while (&& (< i (Std.Bytes.len s)) (>= (entry_chr s i) 32) (<= (entry_chr s i) 126))
        (set i (+ i 1)))
      (== i (Std.Bytes.len s))))
  (fn em_cells ((l Std.Foreign.C.VoidPtr) (raw String)) (returns Int)
    (do
      (let data (entry_bytes raw))
      (if (em_plain data) (Std.Bytes.len data)
        (do
          (let nul (Std.Bytes.Slice.find_byte (Std.Bytes.slice data) (Std.Byte.from_int 0) 0))
          (em_vim l "fn" "strdisplaywidth")
          (em_pushhex l (if (>= nul 0) (entry_sub data 0 nul) raw))
          (em_call l 1 1)
          (let size (NativePicker.at_int l -1))
          (NativePicker.set_top l -2)
          size))))
  (fn em_step ((s Std.Bytes) (i Int)) (returns Int)
    (do
      (let c (entry_chr s i))
      (let size (if (&& (>= c 194) (< c 224)) 2
        (if (&& (>= c 224) (< c 240)) 3 (if (&& (>= c 240) (< c 245)) 4 1))))
      (let (mut j) 1)
      (while (&& (< j size) (>= (entry_chr s (+ i j)) 128) (< (entry_chr s (+ i j)) 192))
        (set j (+ j 1)))
      (if (== j size) j 1)))
  (fn em_metrics ((l Std.Foreign.C.VoidPtr) (s Std.Bytes)) (returns Std.Bytes)
    (if (em_plain s) (Std.String.to_bytes "")
      (do
        (let out (Std.Bytes.Buf.new))
        (let (mut i) 0)
        (while (< i (Std.Bytes.len s))
          (do
            (let step (em_step s i))
            (let width (em_cells l (entry_sub s i (+ i step))))
            (Std.Bytes.Buf.push_byte out (Std.Byte.from_int step))
            (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (/ width 256)))
            (Std.Bytes.Buf.push_byte out (Std.Byte.from_int (Std.Int.remainder width 256)))
            (set i (+ i step))))
        (Std.Bytes.Buf.take out))))
  (fn em_clip ((l Std.Foreign.C.VoidPtr) (s String) (limit Int) (marker String) (direction Int)) (returns String)
    (do
      (let cells (em_cells l s))
      (if (<= cells limit) s
        (do
          (let bytes (entry_bytes s))
          (entry_clip bytes cells limit marker (em_cells l marker) direction (em_metrics l bytes))))))
  (fn em_align ((l Std.Foreign.C.VoidPtr) (s String) (limit Int) (right Bool)) (returns String)
    (if (< limit 0) s
      (do
        (let value (em_clip l s limit "e280a6" 1))
        (entry_pad value (+ (/ (Std.String.raw_byte_len value) 2) (- limit (em_cells l value))) right))))
  ; Rendering can be the first operation that needs telescope.state.
  ; Query it before resolving column widths so the first row uses the
  ; results window and excludes the picker caret, even on a cold start.
  (fn em_display_state ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (em_get l -10002 "require")
      (LuaApi.push l "telescope.state")
      ; Standalone entry tooling has no picker state or results window.
      (if (Std.Bool.not (LuaApi.call l 1 1))
        (do (NativePicker.set_top l -2) (LuaApi.Raw.lua_pushnil l)))
      (LuaApi.top l)))
  (fn em_win_number ((l Std.Foreign.C.VoidPtr) (name String) (window Int)) (returns Int)
    (do
      (em_vim l "api" name)
      (LuaApi.Raw.lua_pushinteger l window)
      (em_call l 1 1)
      (let value (NativePicker.at_int l -1))
      (NativePicker.set_top l -2)
      value))
  (type EmScreen (record (.width Int) (.height Int)))
  (fn em_screen ((l Std.Foreign.C.VoidPtr) (config Int)) (returns EmScreen)
    (do
      (let mark (LuaApi.top l))
      (let state (em_display_state l))
      (let (mut win) 0)
      (let (mut caret) 0)
      (if (== (LuaApi.type_at l state) 5)
        (do
          (let get (em_field l state "get_status"))
          (if (== (LuaApi.type_at l get) 6)
            (do
              (em_get l config "prompt_bufnr")
              (if (== (LuaApi.type_at l -1) 0)
                (do (NativePicker.set_top l -2) (em_vim l "api" "nvim_get_current_buf") (em_call l 0 1)))
              (em_call l 1 1)
              (if (== (LuaApi.type_at l get) 5)
                (do
                  (let layout (em_field l get "layout"))
                  (if (== (LuaApi.type_at l layout) 5)
                    (do
                      (let results (em_field l layout "results"))
                      (if (== (LuaApi.type_at l results) 5)
                        (set win (NativePicker.at_int l (em_field l results "winid"))))))
                  (let picker (em_field l get "picker"))
                  (if (== (LuaApi.type_at l picker) 5) (set caret (NativePicker.length l (em_field l picker "selection_caret"))))))))))
      (NativePicker.set_top l mark)
      (EmScreen .width (- (em_win_number l "nvim_win_get_width" win) caret)
                .height (em_win_number l "nvim_win_get_height" win))))
  (fn em_invalid_width ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do (LuaApi.push l "Invalid configuration option for 'width'") (error :entry_callback)))
  (fn em_resolve_width ((l Std.Foreign.C.VoidPtr) (size EmScreen) (slot Int) (depth Int)) (returns Int)
    (do
      (let screen (.width size))
      (let kind (LuaApi.type_at l slot))
      (if (> depth 12) (em_invalid_width l)
        (match kind
          (3
           (do
             (let fraction (LuaApi.Raw.lua_tonumber l (LuaApi.c slot)))
             (if (< fraction 0.0) (em_invalid_width l)
               (if (< fraction 1.0)
                 (Std.Float.whole_to_int (Std.Float.floored (* fraction (Std.Float.from_int screen))))
                 (if (> fraction (Std.Float.from_int screen)) screen (NativePicker.at_int l slot))))))
          (6
           (do
             (NativePicker.push_value l slot)
             (LuaApi.Raw.lua_pushnil l)
             (LuaApi.Raw.lua_pushinteger l screen)
             (LuaApi.Raw.lua_pushinteger l (.height size))
             (em_call l 3 1)
             (let result (NativePicker.at_int l -1))
             (NativePicker.set_top l -2)
             result))
          (5
           (do
             (let mark (LuaApi.top l))
             (let pad (em_field l slot "padding"))
             (let result
               (if (NativePicker.at_bool l pad)
                 (- screen (* 2 (em_resolve_width l size pad (+ depth 1))))
                 (do
                   (let part (em_geti l slot 1))
                   (let high (em_field l slot "max"))
                   (let low (em_field l slot "min"))
                   (let calc (em_resolve_width l size part (+ depth 1)))
                   (if (NativePicker.at_bool l high) (if (> calc (NativePicker.at_int l high)) (NativePicker.at_int l high) calc)
                     (if (NativePicker.at_bool l low) (if (< calc (NativePicker.at_int l low)) (NativePicker.at_int l low) calc)
                       (em_invalid_width l))))))
             (NativePicker.set_top l mark)
             result))
          (_ (em_invalid_width l))))))
  (fn em_width ((l Std.Foreign.C.VoidPtr) (cfg Int) (cache Int) (spec Int) (index Int)) (returns Int)
    (if (!= (LuaApi.type_at l spec) 5) -1
      (do
        (let mark (LuaApi.top l))
        (let cached (em_geti l cache index))
        (let result
          (if (NativePicker.at_bool l cached) (NativePicker.at_int l cached)
            (do
              (let width (em_field l spec "width"))
              (if (NativePicker.at_bool l width)
                (do
                  (let value (em_resolve_width l (em_screen l cfg) width 0))
                  (LuaApi.Raw.lua_pushinteger l value)
                  (em_puti l cache index)
                  value)
                -1))))
        (NativePicker.set_top l mark)
        result)))
  (fn em_shift_styles ((l Std.Foreign.C.VoidPtr) (target Int) (source Int) (offset Int)) (returns Unit)
    (do
      (let (mut i) 1)
      (let size (NativePicker.length l source))
      (while (<= i size)
        (do
          (let pair (em_geti l source i))
          (if (== (LuaApi.type_at l pair) 5)
            (do
              (let range (em_geti l pair 1))
              (let group (em_geti l pair 2))
              (if (== (LuaApi.type_at l range) 5)
                (do
                  (let start (NativePicker.at_int l (em_geti l range 1)))
                  (let stop (NativePicker.at_int l (em_geti l range 2)))
                  (em_style l target (+ start offset) (+ stop offset) group)))))
          (NativePicker.set_top l (- pair 1))
          (set i (+ i 1))))))
  (fn em_mark_chars ((l Std.Foreign.C.VoidPtr) (styles Int) (chars Int) (text String)) (returns Unit)
    (do
      (let bytes (entry_bytes text))
      (let (mut i) 0)
      (while (< i (Std.Bytes.len bytes))
        (do
          (em_pushhex l (entry_sub bytes i (+ i 1)))
          (em_lookup l chars)
          (if (NativePicker.at_bool l -1) (em_style l styles i (+ i 1) (LuaApi.top l)))
          (NativePicker.set_top l -2)
          (set i (+ i 1))))))
  (fn em_display_create ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (NativePicker.set_top l 1)
      (let items (em_field l 1 "items"))
      (em_target l items)
      (let cache (em_table l 8 2))
      (let specs (em_table l (NativePicker.length l items) 0))
      (let right (em_table l (NativePicker.length l items) 0))
      (em_copy l cache "specs" specs)
      (em_copy l cache "right" right)
      ; The public generator freezes the number of columns and justification
      ; at create(), but reads a width on the first row where that column occurs.
      (let (mut i) 1)
      (let (mut more) true)
      (while (&& more (<= i (NativePicker.length l items)))
        (do
          (let item (em_geti l items i))
          (if (== (LuaApi.type_at l item) 0) (set more false)
            (do
              (let sized (em_flag l item "width" false))
              (if sized (NativePicker.push_value l item) (LuaApi.boolean l false))
              (em_puti l specs i)
              (LuaApi.boolean l (&& sized (em_flag l item "right_justify" false)))
              (em_puti l right i)))
          (NativePicker.set_top l right)
          (set i (+ i 1))))
      (em_closure l 4 1 cache)
      1))
  (fn em_render ((l Std.Foreign.C.VoidPtr) (cfg Int) (items Int) (cache Int) (internal Bool)) (returns Int)
    (do
      (em_check l 48)
      (let specs (if internal (em_field l cfg "items") (em_field l cache "specs")))
      (let alignment (if internal 0 (em_field l cache "right")))
      (let sep_slot (em_field l cfg "separator"))
      (let sep (if (NativePicker.at_bool l sep_slot) (em_hex l sep_slot) "e29482"))
      (let sep_width (/ (Std.String.raw_byte_len sep) 2))
      (let styles (em_table l 8 0))
      (let separators (Std.Array.Buf.new))
      (let out (Std.String.Buf.new))
      (let (mut i) 1)
      (let (mut offset) 0)
      (let count (NativePicker.length l specs))
      (while (<= i count)
        (do
          (let item (em_geti l items i))
          (if (!= (LuaApi.type_at l item) 0)
            (do
              (let spec (em_geti l specs i))
              (let width (em_width l cfg cache spec i))
              (let right (if internal
                           (&& (== (LuaApi.type_at l spec) 5) (em_flag l spec "right_justify" false))
                           (NativePicker.at_bool l (em_geti l alignment i))))
              (let pair (== (LuaApi.type_at l item) 5))
              (let text (if pair (em_geti l item 1) item))
              (let group (if pair (em_geti l item 2) 0))
              (if (|| (>= width 0) (!= (LuaApi.type_at l text) 0))
                (do
                  (let label (em_align l (em_shex l text) width right))
                  (let size (/ (Std.String.raw_byte_len label) 2))
                  (if (> (Std.Array.Buf.len separators) 0) (Std.String.Buf.push out sep))
                  (Std.String.Buf.push out label)
                  (if (&& pair (NativePicker.at_bool l group))
                    (match (LuaApi.type_at l group)
                      (6 (do (NativePicker.push_value l group) (em_call l 0 1) (em_shift_styles l styles (LuaApi.top l) offset)))
                      (_ (if (&& internal (== (LuaApi.type_at l group) 5))
                           (em_shift_styles l styles group offset)
                           (em_style l styles offset (+ offset (entry_unpad (entry_bytes label) size)) group)))))
                  (Std.Array.Buf.push separators (+ offset size))
                  (set offset (+ (+ offset size) sep_width))))))
          (NativePicker.set_top l styles)
          (set i (+ i 1))))
      (let marker (em_field l cfg "separator_hl"))
      (if (NativePicker.at_bool l marker)
        (for (start (Std.Array.Buf.take separators))
          (em_style l styles start (+ start sep_width) marker)))
      (let result (Std.String.Buf.take out))
      (let chars (em_field l cfg "hl_chars"))
      (if (== (LuaApi.type_at l chars) 5) (em_mark_chars l styles chars result))
      (em_pushhex l result)
      (NativePicker.push_value l styles)
      2))
  (fn em_display_resolve ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (NativePicker.set_top l 2)
      (let first (em_field l 2 "display"))
      (if (== (LuaApi.type_at l first) 6)
        (do
          (em_get l 1 "_increment")
          (NativePicker.push_value l 1)
          (LuaApi.push l "display_fn")
          (em_call l 2 0)
          (em_get l 2 "display")
          (NativePicker.push_value l 2)
          (NativePicker.push_value l 1)
          (em_call l 2 2))
        (do
          (em_get l 2 "display")
          (LuaApi.Raw.lua_pushnil l)))
      (if (== (LuaApi.type_at l 4) 4) 2 0)))
  (fn em_display_dispatch ((l Std.Foreign.C.VoidPtr)) (returns Int)
    (do
      (em_check l 48)
      (match (NativePicker.at_int l -10003)
        (0 (do
             (let loader (em_loader l))
             (let module (em_table l 0 3))
             (em_export l module loader "truncate" 1)
             (em_export l module loader "resolve" 2)
             (em_export l module loader "create" 3)
             1))
        (1 (do
             (NativePicker.set_top l 4)
             (let marker (if (NativePicker.at_bool l 3) (em_hex l 3) "e280a6"))
             (let direction (if (NativePicker.at_bool l 4) (NativePicker.at_int l 4) 1))
             (em_pushhex l (em_clip l (em_shex l 1) (NativePicker.at_int l 2) marker direction))
             1))
        (2 (em_display_resolve l))
        (3 (em_display_create l))
        (4 (em_render l -10005 1 -10006 false))
        (_ 0))))
)
