; Geometry for Telescope's seven layout strategies. Coordinates are the 1-based
; plenary.popup coordinates expected by the picker, not nvim_open_win offsets.
; Binary64 is intentional: Lua callbacks may return non-integral dimensions.
(add
  (module TelescopeLayout
    (type N Std.Float)
    (type Bounds (record (.cols N) (.rows N)))
    (type Point (record (.x N) (.y N)))
    (type Rect (record (.x N) (.y N) (.width N) (.height N)))
    (type Settings
      (record (.screen Bounds) (.border N) (.tab N) (.preview String)
        (.mirror Bool) (.position String) (.anchor String) (.padding N)
        (.cutoff N) (.width String) (.height String)
        (.preview_width String) (.preview_height String)
        (.origin Point) (.cursor Point) (.winbar N)))

    (fn min_n ((a N) (b N)) (returns N) (if (< a b) a b))
    (fn max_n ((a N) (b N)) (returns N) (if (> a b) a b))
    (fn str ((n N)) (returns String) (Std.Float.to_string n))
    (fn csv ((fields (Std.Array String))) (returns String) (Std.String.join fields (~sep ",")))
    (fn num ((value String)) (returns N) (errors (:invalid String))
      (match (Std.Float.parse value)
        (n (if (Std.Float.is_finite n) n (error (:invalid "non-finite layout value"))))
        ((error :not_a_float) (error (:invalid "expected numeric layout value")))))
    (fn flag ((value String)) (returns Bool) (errors (:invalid String))
      (match value
        ("0" false)
        ("1" true)
        (_ (error (:invalid "expected layout flag")))))
    (fn top_prompt ((s Settings)) (returns Bool) (errors (:invalid String))
      (match (.position s)
        ("top" true)
        ("bottom" false)
        (_ (error (:invalid "Unknown prompt_position")))))

    ; Dimension wire forms: n:number, extent, min:ratio:limit, max:ratio:limit,
    ; p:dimension, callback, raw:number. A missing preview dimension gets a
    ; strategy-specific default. Defer a callback until its actual bounds are
    ; known; the host resends this request with just that answer replaced.
    (fn dim ((spec String) (key String) (box Bounds) (horizontal Bool) (depth Int))
      (returns N) (errors (:invalid String) (:callback String N N))
      (do
        (let extent (if horizontal (.cols box) (.rows box)))
        (if (> depth 64) (error (:invalid "too many nested padding options")))
        (match (Std.String.strip_prefix spec (~prefix "p:"))
          ((Std.Option.Some pad)
            (Std.Float.floored (- extent (* 2.0 (dim pad key box horizontal (+ depth 1))))))
          (Std.Option.None
            (match (Std.String.split spec (~on ":"))
              (["extent"] extent)
              (["n" amount]
                (do
                  (let n (num amount))
                  (if (< n 0.0) (error (:invalid key)))
                  (if (< n 1.0) (Std.Float.floored (* extent n)) (min_n extent n))))
              ([kind ratio bound]
                (do
                  (let fraction (num ratio))
                  (if (|| (< fraction 0.0) (>= fraction 1.0)) (error (:invalid key)))
                  (let size (Std.Float.floored (* extent fraction)))
                  (let limit (if (== bound "extent") Std.Float.infinity (num bound)))
                  (match kind
                    ("max" (min_n size limit))
                    ("min" (max_n size limit))
                    (_ (error (:invalid key))))))
              (["callback"] (error (:callback key (.cols box) (.rows box))))
              (["raw" "extent"] extent)
              (["raw" value] (num value))
              (_ (error (:invalid (if (> depth 0) "padding" key)))))))))

    (fn cardinal ((anchor String) (direction String)) (returns Bool)
      (Std.String.contains anchor (~needle direction)))
    (fn edge ((size N) (limit N) (padding N) (near Bool) (far Bool)) (returns N)
      (if near (+ (Std.Float.ceiled (/ (- size limit) 2.0)) padding)
        (if far (- (Std.Float.ceiled (/ (- limit size) 2.0)) padding) 0.0)))
    (fn offset ((anchor String) (w N) (h N) (screen Bounds) (pad N)) (returns Point)
      (if (== anchor "CENTER") (Point .x 0.0 .y 0.0)
        (Point .x (edge w (.cols screen) pad (cardinal anchor "W") (cardinal anchor "E"))
               .y (edge h (.rows screen) pad (cardinal anchor "N") (cardinal anchor "S")))))

    ; Minimum space wins over the screen cap on undersized grids, as upstream.
    (fn fit ((size N) (limit N) (border N) (windows N) (borders N) (gaps N))
      (returns (tuple N N))
      (do
        (let space (if (== border 0.0) gaps borders))
        (tuple (max_n (min_n size limit) (+ windows space)) space)))
    (fn centered ((limit N) (size N) (border N)) (returns N)
      (+ (+ (Std.Float.floored (/ (- limit size) 2.0)) border) 1.0))
    (fn rect ((x N) (y N) (w N) (h N)) (returns Rect)
      (Rect .x x .y y .width w .height h))
    (fn encode_rect ((r Rect)) (returns String)
      (csv [(str (.x r)) (str (.y r)) (str (.width r)) (str (.height r))]))
    (fn plan ((s Settings) (visible Bool) (prompt Rect) (results Rect) (preview Rect)
        (?titles String (= "---")) (?result_border String (= "-")) (?current Bool (= false)))
      (returns String)
      (do
        (let state (if visible "show"
          (if (&& (== current false) (== (.preview s) "nil")) "nil" "hide")))
        (csv ["windows" state titles result_border
          (encode_rect prompt) (encode_rect results) (encode_rect preview)])))
    (fn enabled ((s Settings) (extent N)) (returns Bool)
      (&& (== (.preview s) "on") (>= extent (.cutoff s))))

    ; Split two columns for horizontal, cursor and bottom_pane. Their default
    ; preview widths and unbordered spacing differ.
    (fn columns ((s Settings) (requested N) (name String))
      (returns (tuple N N N)) (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let cols (.cols screen))
        (let bs (.border s))
        (if (enabled s cols)
          (do
            (let (tuple w space) (fit requested cols bs 2.0 4.0 (if (== name "horizontal") 1.0 0.0)))
            (let pw
              (if (== (.preview_width s) "-")
                (match name
                  ("horizontal" (if (< w 150.0) (Std.Float.floored (* w 0.4))
                    (if (< w 200.0) 80.0 120.0)))
                  ("cursor" (Std.Float.floored (* w (/ 2.0 3.0))))
                  (_ (Std.Float.floored (* w 0.5))))
                (dim (.preview_width s) "preview_width" (with screen .cols w) true 0)))
            (tuple w (- (- w pw) space) pw))
          (if (== name "bottom_pane")
            (tuple cols (- cols (* 2.0 bs)) 0.0)
            (do
              (let (tuple w space) (fit requested cols bs 1.0 2.0 0.0))
              (tuple w (- w space) 0.0))))))

    (fn horizontal ((s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let bs (.border s))
        (let width (dim (.width s) "width" screen true 0))
        (let height (dim (.height s) "height" screen false 0))
        (let (tuple w rw pw) (columns s width "horizontal"))
        (let (tuple h space) (fit height (.rows screen) bs 2.0 4.0 1.0))
        (let rh (- (- h 1.0) space))
        (let top (top_prompt s))
        (let shift (offset (.anchor s) w h screen (.padding s)))
        ; Apply the anchor last, preserving the upstream order of operations
        ; even for custom callbacks returning a fractional number of cells.
        (let x (centered (.cols screen) w bs))
        (let y (centered (.rows screen) h bs))
        (let rx (+ (if (.mirror s) (+ (+ (+ x pw) 1.0) bs) x) (.x shift)))
        (let px (+ (if (.mirror s) x (+ (+ (+ x rw) 1.0) bs)) (.x shift)))
        (let py (if top y (+ (+ (+ y rh) 1.0) bs)))
        (let ry (if top (+ (+ y 2.0) bs) y))
        (plan s (> pw 0.0)
          (rect rx (+ (+ py (.y shift)) (.tab s)) rw 1.0)
          (rect rx (+ (+ ry (.y shift)) (.tab s)) rw rh)
          (rect px (+ (+ y (.y shift)) (.tab s)) pw (- h (* 2.0 bs))))))

    (fn vertical ((s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let bs (.border s))
        (let width (dim (.width s) "width" screen true 0))
        (let height (dim (.height s) "height" screen false 0))
        (let (tuple w ws) (fit width (.cols screen) bs 1.0 2.0 0.0))
        (let rw (- w ws))
        (let show (enabled s (.rows screen)))
        (let (tuple h hs) (if show
          (fit height (.rows screen) bs 3.0 6.0 2.0)
          (fit height (.rows screen) bs 2.0 4.0 1.0)))
        (let ph (if show
          (if (== (.preview_height s) "-") (Std.Float.floored (* h 0.5))
            (dim (.preview_height s) "preview_height" (with screen .rows h) false 0))
          0.0))
        (let rh (- (- (- h ph) 1.0) hs))
        (let top (top_prompt s))
        (let shift (offset (.anchor s) w h screen (.padding s)))
        (let x (+ (centered (.cols screen) w bs) (.x shift)))
        (let gap (+ 1.0 bs))
        (let start (centered (.rows screen) h bs))
        (let block (if (|| (.mirror s) (== ph 0.0)) start (+ (+ start ph) gap)))
        (let py (if top block (+ (+ block rh) gap)))
        (let ry (if top (+ (+ block 1.0) gap) block))
        (let vy (if (.mirror s)
          (if top (+ (+ ry rh) gap) (+ (+ py 1.0) gap)) start))
        (plan s (> ph 0.0)
          (rect x (+ (+ py (.y shift)) (.tab s)) rw 1.0)
          (rect x (+ (+ ry (.y shift)) (.tab s)) rw rh)
          (rect x (+ (+ vy (.y shift)) (.tab s)) rw ph))))

    (fn center ((s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let bs (.border s))
        (let width (dim (.width s) "width" screen true 0))
        (let height (dim (.height s) "height" screen false 0))
        (let (tuple w ws) (fit width (.cols screen) bs 1.0 2.0 0.0))
        (let (tuple h hs) (fit height (.rows screen) bs 2.0 3.0 0.0))
        (let rw (- w ws))
        (let rh (- (- h 1.0) hs))
        (let top (top_prompt s))
        (let anchor (.anchor s))
        (let shift (offset anchor w h screen (.padding s)))
        (let x (+ (centered (.cols screen) w bs) (.x shift)))
        (let y (Std.Float.floored (+ (- (/ (.rows screen) 2.0) (/ (+ rh (* 2.0 bs)) 2.0)) 1.0)))
        (let py (+ (if top y (+ (+ y rh) bs)) (.y shift)))
        (let ry (+ (if top (+ (+ y 1.0) bs) y) (.y shift)))
        (let block (min_n py ry))
        ; The literal CENTER has no anchor displacement but still contains N.
        (let below (if (cardinal anchor "S") false (|| (cardinal anchor "N") (.mirror s))))
        (let vy (if below (+ (+ (+ block rh) 2.0) (* 2.0 bs)) (+ 1.0 bs)))
        (let ph (if below (+ (- (- (.rows screen) vy) bs) 1.0)
          (- block (+ 2.0 (* 2.0 bs)))))
        (let tab (.tab s))
        (plan s (&& (enabled s (.rows screen)) (> ph 0.0))
          (rect x (+ py tab) rw 1.0) (rect x (+ ry tab) rw rh) (rect x (+ vy tab) rw ph)
          (~titles (if top "---" "S--")))))

    (fn cursor ((s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let bs (.border s))
        ; Cursor measures height before width, including function-valued options.
        (let height (dim (.height s) "height" screen false 0))
        (let width (dim (.width s) "width" screen true 0))
        (let (tuple h hs) (fit height (.rows screen) bs 2.0 3.0 0.0))
        (let rh (- (- h 1.0) hs))
        (let (tuple w rw pw) (columns s width "cursor"))
        (let start_y (+ (+ (+ (.y (.cursor s)) (.y (.origin s))) bs) (.winbar s)))
        (let start_x (+ (.x (.cursor s)) (.x (.origin s))))
        (let y (+ (if (> (- (+ start_y h) 1.0) (.rows screen)) (- (- start_y h) 1.0) start_y) 1.0))
        (let x (+ (if (>= (- (+ start_x w) 1.0) (.cols screen)) (- (.cols screen) w) start_x) 1.0))
        (plan s (> pw 0.0) (rect x y rw 1.0)
          (rect x (+ (+ y bs) 1.0) rw rh)
          (rect (+ (+ x (* bs 2.0)) rw) y pw (- h (* 2.0 bs))))))

    (fn current_buffer ((s Settings)) (returns String)
      (do
        (let screen (.screen s))
        (let gap (+ 1.0 (.border s)))
        (let show (== (.preview s) "on"))
        (let w (- (.cols screen) (* 2.0 gap)))
        (let rh (if show 10.0 (- (- (.rows screen) 1.0) (* 3.0 gap))))
        (let ph (if show (- (- (- (.rows screen) rh) 1.0) (* 4.0 gap)) 0.0))
        (let x (+ (+ (.x (.origin s)) gap) 1.0))
        (let y (+ (+ (.y (.origin s)) gap) 1.0))
        (let ry (if show (+ (+ y ph) gap) y))
        (plan s (> ph 0.0) (rect x (+ (+ ry rh) gap) w 1.0)
          (rect x ry w rh) (rect x y w ph) (~current true))))

    (fn bottom_pane ((s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (do
        (let screen (.screen s))
        (let rows (.rows screen))
        (let bs (.border s))
        (let height (if (== (.height s) "raw:nil") 25.0
          (dim (.height s) "height" screen false 0)))
        ; Only numeric padding is halved. Function-valued padding stays two-sided.
        (let padded (if (Std.String.starts_with (.height s) (~prefix "p:n:"))
          (Std.Float.floored (/ (+ rows height) 2.0)) height))
        (let (tuple h _) (fit padded rows bs 2.0 3.0 0.0))
        (let rh (- (- h 1.0) (* 2.0 bs)))
        (let (tuple _ rw pw) (columns s (.cols screen) "bottom_pane"))
        (let top (top_prompt s))
        (let y (+ (- (- rows rh) (+ 1.0 bs)) 1.0))
        (let py (if top y (- rows bs)))
        (let ry (if top (+ y 1.0) y))
        (let vy (if top (+ ry bs) ry))
        (let mirror (&& (.mirror s) (> pw 0.0)))
        (let rx (if mirror (+ (+ pw (* 3.0 bs)) 1.0) (+ bs 1.0)))
        (let vx (if mirror (+ bs 1.0) (+ (+ rw (* 3.0 bs)) 1.0)))
        (let tab (.tab s))
        (plan s (> pw 0.0)
          (rect 0.0 (+ py tab) (- (.cols screen) (* 2.0 bs)) 1.0)
          (rect rx (+ ry tab) rw rh) (rect vx (+ vy tab) pw (- rh bs))
          (~titles (if top "-SS" "S--"))
          (~result_border (if top "0111" "1101")))))

    ; Return origins, not serialized option values. A Lua object may be a
    ; function, a table with identity, or false. None can be conflated with nil.
    ; Per-key mask: category, strategy override, general override, strategy
    ; default, general default. A nested strategy table is merged by Neovim.
    (fn choose ((mask String)) (returns String) (errors (:invalid String))
      (match (Std.String.chars mask)
        ([kind specific general strategy defaults]
          (do
            (let tag (Std.Char.to_string kind))
            (let local_value (Std.Char.to_string specific))
            (if (== tag "u") "!"
              (if (== tag "p") "-"
                (if (&& (== tag "n") (== local_value "t")) "m"
                  (if (!= local_value "0") "1"
                    (if (!= (Std.Char.to_string general) "0") "2"
                      (if (!= (Std.Char.to_string strategy) "0") "3"
                        (if (!= (Std.Char.to_string defaults) "0") "4" "-")))))))))
        (_ (error (:invalid "bad configuration mask")))))

    (fn window_sources ((kind String) (first String) (preview String) (results String) (prompt String))
      (returns String) (errors (:invalid String))
      (match kind
        ("nil" "ddd")
        ("single" "vvv")
        ("map"
          (do
            (let fallback (if (flag first) "f" "d"))
            (Std.String.join
              [(if (flag preview) "s" fallback)
               (if (flag results) "s" fallback)
               (if (flag prompt) "s" fallback)] (~sep ""))))
        (_ (error (:invalid "bad window option mask")))))

    ; A single source for runtime validation, the public _configurations tables,
    ; and help generation. The shared and unique groups are each alphabetical.
    (fn common ((name String)) (returns (Std.Array String))
      (match name
        ("current_buffer" [])
        ("cursor" ["height" "scroll_speed" "width"])
        (_ ["anchor" "anchor_padding" "height" "mirror" "prompt_position" "scroll_speed" "width"])))
    (fn unique ((name String)) (returns (Std.Array String))
      (match name
        ("vertical" ["preview_cutoff" "preview_height"])
        ("center" ["preview_cutoff"])
        ("flex" ["flip_columns" "flip_lines" "horizontal" "vertical"])
        ("current_buffer" [])
        (_ ["preview_cutoff" "preview_width"])))
    (fn description ((name String) (key String)) (returns (Std.Array String))
      (match key
        ("anchor" ["Which edge/corner to pin the picker to" "See |resolver.resolve_anchor_pos()|"])
        ("anchor_padding" ["Specifies an amount of additional padding around the anchor"
          "Values should be a positive integer"])
        ("height" (if (== name "center")
          ["Controls the height of the results window in the center layout."
           "Does not control the entire layout height #8212# setting this too high can shrink or obscure the preview window."
           "See |resolver.resolve_height()|"]
          ["How tall to make Telescope's entire layout" "See |resolver.resolve_height()|"]))
        ("mirror" ["Flip the location of the results/prompt and preview windows"])
        ("prompt_position" ["Where to place prompt window." "Available Values: 'bottom', 'top'"])
        ("scroll_speed" ["The number of lines to scroll through the previewer"])
        ("width" ["How wide to make Telescope's entire layout" "See |resolver.resolve_width()|"])
        ("preview_cutoff" (if (|| (== name "vertical") (== name "center"))
          ["When lines are less than this value, the preview will be disabled"]
          ["When columns are less than this value, the preview will be disabled"]))
        ("preview_height" ["Change the height of Telescope's preview window" "See |resolver.resolve_height()|"])
        ("preview_width" ["Change the width of Telescope's preview window" "See |resolver.resolve_width()|"])
        ("flip_columns" ["The number of columns required to move to horizontal mode"])
        ("flip_lines" ["The number of lines required to move to horizontal mode"])
        ("horizontal" ["Options to pass when switching to horizontal layout"])
        ("vertical" ["Options to pass when switching to vertical layout"])
        (_ [])))
    (fn schemas () (returns String)
      (do
        (let buf (Std.String.Buf.new))
        (for (name ["horizontal" "vertical" "center" "cursor" "flex" "current_buffer" "bottom_pane"])
          (do
            (if (!= name "horizontal") (Std.String.Buf.push_str buf ";"))
            (Std.String.Buf.push_str buf name)
            (for (key (Std.Array.append (common name) (unique name)))
              (do
                (Std.String.Buf.push_str buf "~")
                (Std.String.Buf.push_str buf key)
                (Std.String.Buf.push_str buf "^")
                (Std.String.Buf.push_str buf (Std.String.join (description name key) (~sep "^")))))))
        (Std.String.Buf.freeze buf)))
    (fn docs ((name String)) (returns String)
      (if (== name "current_buffer") ""
        (do
          (let buf (Std.String.Buf.new))
          (Std.String.Buf.push_str buf "<pre>")
          (for (group ["shared" "unique"])
            (do
              (if (== group "unique") (Std.String.Buf.push_str buf "~"))
              (Std.String.Buf.push_str buf "~`picker.layout_config` ")
              (Std.String.Buf.push_str buf group)
              (Std.String.Buf.push_str buf " options:")
              (for (key (if (== group "shared") (common name) (unique name)))
                (do
                  (let lines (description name key))
                  (Std.String.Buf.push_str buf "~  #8226# ")
                  (Std.String.Buf.push_str buf key)
                  (Std.String.Buf.push_str buf ":")
                  (for (line lines)
                    (do
                      (Std.String.Buf.push_str buf (if (== (Std.Array.len lines) 1) " " "~    #8226# "))
                      (Std.String.Buf.push_str buf line)))))))
          (Std.String.Buf.push_str buf "~</pre>")
          (Std.String.Buf.freeze buf))))

    ; Themes use Unicode border glyphs. Only decimal code points cross the
    ; printable-ASCII wire, including significant spaces and one-glyph borders.
    (fn glyphs ((text String)) (returns String)
      (Std.String.join
        (Std.Array.map (Std.String.chars text) (~f (fn (ch) (Std.Int.to_string (Std.Char.code ch)))))
        (~sep ":")))
    (fn theme ((name String) (position String)) (returns String) (errors (:invalid String))
      (do
        (let bottom (== position "bottom"))
        (let plain (glyphs "─│─│╭╮╯╰"))
        (let top_prompt_border (glyphs "─│ │╭╮││"))
        (let bottom_results (glyphs "─│─│├┤╯╰"))
        (match name
          ("dropdown" (csv [name "center" "ascending" "false" "true" "cap:80" "cap:15" "1"
            (if bottom plain top_prompt_border)
            (if bottom (glyphs "─│─│╭╮┤├") bottom_results) plain]))
          ("cursor" (csv [name "cursor" "ascending" "false" "-" "80" "9" "-"
            top_prompt_border bottom_results plain]))
          ("ivy" (csv [name "bottom_pane" "ascending" "-" "true" "-" "25" "-"
            (if bottom (glyphs "  ─   ──") (glyphs "─   ──  "))
            (if bottom (glyphs "─   ──  ") (glyphs " "))
            (if bottom (glyphs "─ ─│┬──╰") plain)]))
          (_ (error (:invalid "unknown Telescope theme"))))))

    ; Fallback when the host embeds a standalone picker without telescope.config.
    (fn defaults () (returns String)
      (Std.String.join
        ["horizontal,0.8,0.9,bottom,120" "vertical,0.8,0.9,bottom,40"
         "center,0.5,0.4,top,40" "cursor,0.8,0.9,-,40" "bottom_pane,-,25,top,120"]
        (~sep ";")))

    ; Public strategies place the upper-left *content* cell (1-based), with
    ; zero meaning center. Neovim's native float wants the outer border cell
    ; (0-based). Keeping this conversion separate preserves the public API.
    (fn axis ((origin N) (size N) (limit N) (near Bool) (far Bool))
      (returns (tuple N N Bool Bool))
      (do
        (let extent (max_n 1.0 (min_n limit (Std.Float.floored size))))
        (let proposed (if (== origin 0.0) (Std.Float.floored (/ (- limit extent) 2.0))
          (Std.Float.floored (- origin 1.0))))
        (let start (max_n 0.0 (min_n proposed (- limit extent))))
        (let before (&& near (> start 0.0)))
        (let after (&& far (< (+ start extent) limit)))
        (tuple (if before (- start 1.0) start) extent before after)))

    (fn border_order ((n String) (top Bool) (right Bool) (bottom Bool) (left Bool))
      (returns String) (errors (:invalid String))
      (do
        (let chars (match n
          ("0" "51627384")
          ("1" "11111111")
          ("2" "21212121")
          ("8" "51627384")
          (_ (error (:invalid "Not enough arguments for borderchars")))))
        (let mask [(&& top left) top (&& top right) right (&& bottom right) bottom (&& bottom left) left])
        (let indices (Std.String.chars chars))
        (let buf (Std.String.Buf.new))
        (let (mut i) 0)
        (for (allow mask)
          (do
            (Std.String.Buf.push_char buf (if allow (Std.Array.at indices i) (Std.Char.from_code 48)))
            (set i (+ i 1))))
        (Std.String.Buf.freeze buf)))

    (fn caption ((positions (Std.Array String)) (side String) (enabled Bool)) (returns String)
      (do
        (let (mut index) 0)
        (let (mut found) "0,center")
        (if enabled
          (for (position positions)
            (do
              (set index (+ index 1))
              (if (cardinal position side)
                (do
                  (let align (if (cardinal position "W") "left"
                    (if (cardinal position "E") "right" "center")))
                  (set found (csv [(Std.Int.to_string index) align]))
                  (break))))))
        found))

    (fn native ((r Rect) (screen Bounds) (tab N) (style String) (count String)
        (t Bool) (rt Bool) (b Bool) (l Bool) (titles (Std.Array String)))
      (returns String) (errors (:invalid String))
      (do
        (let visible (!= style "none"))
        (let full (&& visible (!= style "shadow")))
        (let (tuple x width left right) (axis (.x r) (.width r) (.cols screen) (&& l full) (&& rt visible)))
        (let remaining (max_n 1.0 (- (.rows screen) tab)))
        (let row (if (== (.y r) 0.0) 0.0 (max_n 1.0 (- (.y r) tab))))
        (let (tuple y height top bottom) (axis row (.height r) remaining (&& t full) (&& b visible)))
        ; A native shadow always consumes the lower and right cell. When
        ; either is clipped, omit the shadow rather than moving the content.
        (let order (if full (border_order count top right bottom left)
          (if (&& right bottom) style "none")))
        (let chars (if (== count "0")
          (glyphs (match style
            ("double" "═║═║╔╗╝╚")
            ("single" "─│─│┌┐┘└")
            ("solid" "        ")
            (_ "─│─│╭╮╯╰"))) "-"))
        (csv [(str x) (str (+ y tab)) (str width) (str height) order chars
          (caption titles "N" top) (caption titles "S" (&& bottom full))])))

    ; Action transitions are pure. The reply names which opaque Lua previewer
    ; to install, or which config slots to update before redrawing the picker.
    (fn toggle_preview ((active Bool) (visible Bool) (hidden Bool)) (returns String)
      (if (&& active visible) "hide" (if (&& hidden (== visible false)) "show" "hold")))

    (fn toggle ((field String) (strategy String) (supported Bool)
        (general String) (branch String) (nested String) (fallback String))
      (returns String) (errors (:invalid String))
      (do
        (let flex (== strategy "flex"))
        (let position (== field "prompt_position"))
        (if (&& (!= field "mirror") (== position false))
          (error (:invalid "unknown layout toggle")))
        (if (|| supported flex)
          (do
            (let current (if flex
              (if (&& position (== nested "-")) (if (== branch "-") fallback branch) nested)
              general))
            (let next (if position
              (if (== current "top") "bottom" "top")
              (if (== current "1") "0" "1")))
            (csv [(if flex "branch" "general") next]))
          (if position "init" "hold"))))

    (fn cycle ((direction String) (previous String) (choices (Std.Array String)))
      (returns String) (errors (:invalid String))
      (do
        (let count (Std.Array.len choices))
        (let old (Std.Option.with_default (Std.String.to_int previous) (~default -1)))
        (if (|| (< old 0) (> old 2147483647)) (error (:invalid "invalid layout cycle index")))
        (let step (match direction
          ("next" 1)
          ("prev" -1)
          (_ (error (:invalid "invalid layout cycle direction")))))
        (if (== count 0) "1,invalid,-"
          (do
            ; The first invocation chooses index 1 in either direction.
            (let pos (+ (- (+ old step) 1) count))
            (let i (if (== old 0) 0 (- pos (* (/ pos count) count))))
            (let change (match (Std.Array.at choices i)
              ("name" "name,first")
              ("default" "table,current")
              ("own" "table,own")
              (_ "invalid,-")))
            (csv [(Std.Int.to_string (+ i 1)) change])))))

    (fn solve ((name String) (s Settings)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (match name
        ("horizontal" (horizontal s))
        ("vertical" (vertical s))
        ("center" (center s))
        ("cursor" (cursor s))
        ("current_buffer" (current_buffer s))
        ("bottom_pane" (bottom_pane s))
        (_ (error (:invalid "unknown layout strategy")))))

    (fn dispatch ((payload String)) (returns String)
      (errors (:invalid String) (:callback String N N))
      (match (Std.String.split payload (~on ","))
        (["defaults"] (defaults))
        (["caption" position]
          (do
            (let side (if (cardinal position "S") "S" "N"))
            (csv [(if (== side "S") "footer" "title") (caption [position] side true)])))
        (["screen" lines cmdheight laststatus]
          (str (max_n 1.0 (- (- (num lines) (num cmdheight))
            (if (== laststatus "0") 0.0 1.0)))))
        (["native" x y w h cols rows style count t rt b l (.. titles)]
          (native (rect (num x) (num y) (num w) (num h))
            (Bounds .cols (num cols) .rows (num rows)) 0.0 style count
            (flag t) (flag rt) (flag b) (flag l) titles))
        (["surface" x y w h cols rows showtabline tabs style count t rt b l (.. titles)]
          (native (rect (num x) (num y) (num w) (num h))
            (Bounds .cols (num cols) .rows (num rows))
            (if (|| (== showtabline "2") (&& (== showtabline "1") (> (num tabs) 1.0))) 1.0 0.0)
            style count
            (flag t) (flag rt) (flag b) (flag l) titles))
        (["action" "preview" active visible hidden]
          (toggle_preview (flag active) (flag visible) (flag hidden)))
        ; toggle_padding is a redraw-only action in the pinned Telescope.
        (["action" "padding"] "refresh")
        (["action" "toggle" field strategy supported general branch nested fallback]
          (toggle field strategy (flag supported) general branch nested fallback))
        (["action" "cycle" direction previous (.. choices)] (cycle direction previous choices))
        (["schema"] (schemas))
        (["docs" name] (docs name))
        (["theme" name position] (theme name position))
        (["cfg" (.. masks)]
          (do
            (let buf (Std.String.Buf.new))
            (for (mask masks) (Std.String.Buf.push_str buf (choose mask)))
            (Std.String.Buf.freeze buf)))
        (["win" kind first preview results prompt]
          (window_sources kind first preview results prompt))
        (["flex" cols rows flip_cols flip_rows default_cols default_rows]
          (do
            (let x (num (if (== flip_cols "-") default_cols flip_cols)))
            (let y (num (if (== flip_rows "-") default_rows flip_rows)))
            (if (&& (< (num cols) x) (>= (num rows) y)) "vertical" "horizontal")))
        (["resolve" key spec cols rows]
          (if (== spec "off") "false"
            (str (dim spec key (Bounds .cols (num cols) .rows (num rows))
              (== key "width") 0))))
        (["anchor" anchor w h cols rows pad]
          (do
            (let delta (offset (Std.String.to_ascii_uppercase anchor) (num w) (num h)
              (Bounds .cols (num cols) .rows (num rows)) (num pad)))
            (csv [(str (.x delta)) (str (.y delta))])))
        (["rects" name cols rows border preview mirror position anchor padding cutoff
           width height pw ph showtabline tabs win_x win_y cursor_x cursor_y winbar]
          (do
            (let tabline (&& (!= name "cursor") (!= name "current_buffer")
              (|| (== showtabline "2") (&& (== showtabline "1") (> (num tabs) 1.0)))))
            (let tab (if tabline 1.0 0.0))
            (solve name
              (Settings
                .screen (Bounds .cols (num cols) .rows (- (num rows) tab))
                .border (if (flag border) 1.0 0.0)
                .tab tab .preview preview .mirror (flag mirror) .position position
                .anchor (Std.String.to_ascii_uppercase anchor)
                .padding (if (== padding "-") 1.0 (num padding))
                .cutoff (if (== cutoff "-") 0.0 (num cutoff))
                .width width .height height .preview_width pw .preview_height ph
                .origin (Point .x (num win_x) .y (num win_y))
                .cursor (Point .x (num cursor_x) .y (num cursor_y))
                .winbar (num winbar)))))
        (_ (error (:invalid "unknown layout request"))))))
  (fn layout_request ((payload String)) (returns String)
    (match (TelescopeLayout.dispatch payload)
      (reply (++ "ok\t" reply))
      ((error (:callback name cols rows))
        (++ "ok\t" (TelescopeLayout.csv ["call" name (Std.Float.to_string cols) (Std.Float.to_string rows)])))
      ((error (:invalid message)) (++ "err\t" message)))))
