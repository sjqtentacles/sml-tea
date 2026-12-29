(* Tests for sml-tea: the Elm Architecture core.

   Covers the counter update algebra, golden SSR HTML (zero FFI), `diffViews`
   integration with sml-vdom, commands/subscriptions as pure data, a
   sml-signal-driven model trace via `simulate`, and form-style error
   accumulation in the model. *)

structure Tests =
struct
  open Harness
  open Tea
  open Html

  (* ---------- a counter program ---------- *)
  datatype msg = Inc | Dec | Reset | Save

  fun counterView m =
    el "div" [("class", "counter")]
      [ el "h1" [] [text "Counter"]
      , el "p" [("id", "count")] [text ("count: " ^ Int.toString m)]
      , el "button" [("id", "dec")] [text "-"]
      , el "button" [("id", "inc")] [text "+"] ]

  val counter : (int, msg) Tea.program =
    { init = (0, [])
    , update = fn m => fn model =>
        (case m of
             Inc => (model + 1, [])
           | Dec => (model - 1, [])
           | Reset => (0, [])
           | Save => (model, [HttpGet { url = "/save?n=" ^ Int.toString model
                                      , onOk = fn _ => Reset }]))
    , view = counterView
    , subs = fn model => if model > 0 then [OnTick (1.0, fn _ => Dec)] else [] }

  (* ---------- a tiny form program (error accumulation) ---------- *)
  datatype fmsg = SetName of string | SetAge of string | Submit
  type fmodel = { name : string, age : string, errors : string list }

  fun isNum s = s <> "" andalso List.all Char.isDigit (String.explode s)

  val form : (fmodel, fmsg) Tea.program =
    { init = ({ name = "", age = "", errors = [] }, [])
    , update = fn m => fn model =>
        (case m of
             SetName s => ({ name = s, age = #age model, errors = #errors model }, [])
           | SetAge s => ({ name = #name model, age = s, errors = #errors model }, [])
           | Submit =>
               let
                 val nameErr = if #name model = "" then ["name required"] else []
                 val ageErr = if isNum (#age model) then [] else ["age must be a number"]
               in
                 ({ name = #name model, age = #age model, errors = nameErr @ ageErr }, [])
               end)
    , view = fn model => el "form" [] [text (#name model)]
    , subs = fn _ => [] }

  (* ---------- patch stringification ---------- *)
  fun pathS p = "[" ^ String.concatWith "," (List.map Int.toString p) ^ "]"
  fun patchS (Vdom.Replace (p, n)) = "Replace(" ^ pathS p ^ "," ^ Html.render n ^ ")"
    | patchS (Vdom.UpdateText (p, s)) = "UpdateText(" ^ pathS p ^ ",\"" ^ s ^ "\")"
    | patchS (Vdom.SetAttr (p, (k, v))) = "SetAttr(" ^ pathS p ^ "," ^ k ^ "=" ^ v ^ ")"
    | patchS (Vdom.RemoveAttr (p, k)) = "RemoveAttr(" ^ pathS p ^ "," ^ k ^ ")"
    | patchS (Vdom.InsertChild (p, i, n)) =
        "InsertChild(" ^ pathS p ^ "," ^ Int.toString i ^ "," ^ Html.render n ^ ")"
    | patchS (Vdom.RemoveChild (p, i)) = "RemoveChild(" ^ pathS p ^ "," ^ Int.toString i ^ ")"
  fun patchesS ps = "[" ^ String.concatWith "; " (List.map patchS ps) ^ "]"

  (* ---------- golden strings ---------- *)
  val viewGolden0 =
      "<div class=\"counter\">" ^
      "<h1>Counter</h1>" ^
      "<p id=\"count\">count: 0</p>" ^
      "<button id=\"dec\">-</button>" ^
      "<button id=\"inc\">+</button>" ^
      "</div>"

  val styles : Css.stylesheet =
    [ { selector = Css.Tag "body", decls = [("font-family", "sans-serif")] } ]

  val pageGolden =
      "<!DOCTYPE html>\n" ^
      "<html><head>" ^
      "<meta charset=\"utf-8\">" ^
      "<title>Counter</title>" ^
      "<style>body {\n  font-family: sans-serif;\n}\n</style>" ^
      "</head><body>" ^ viewGolden0 ^ "</body></html>"

  fun runAll () =
    let
      (* ---- update algebra ---- *)
      val () = section "update"
      val (m1, c1) = step counter Inc 0
      val () = checkInt "step Inc 0 -> 1" (1, m1)
      val () = check "step Inc emits no command" (List.null c1)
      val () = checkInt "step Dec 5 -> 4" (4, #1 (step counter Dec 5))
      val () = checkInt "step Reset -> 0" (0, #1 (step counter Reset 9))

      val (rm, rc) = run counter [Inc, Inc, Dec]
      val () = checkInt "run [Inc,Inc,Dec] from 0 -> 1" (1, rm)
      val () = check "run emits no commands" (List.null rc)

      (* ---- commands are pure data ---- *)
      val () = section "commands as data"
      val (sm, sc) = step counter Save 5
      val () = checkInt "Save keeps model" (5, sm)
      val () =
        (case sc of
             [HttpGet { url, onOk }] =>
               ( checkString "Save command url" ("/save?n=5", url)
               ; check "Save command onOk yields Reset" (onOk "ignored" = Reset) )
           | _ => check "Save produced a single HttpGet command" false)

      (* ---- subscriptions are pure data ---- *)
      val () = section "subscriptions"
      val () = check "no subs at rest" (List.null (subscriptions counter 0))
      val () =
        (case subscriptions counter 3 of
             [OnTick (period, f)] =>
               ( check "tick period is 1.0" (Real.== (period, 1.0))
               ; check "tick fires Dec" (f 0.0 = Dec) )
           | _ => check "active model has one OnTick sub" false)

      (* ---- zero-FFI SSR: golden HTML ---- *)
      val () = section "render (SSR)"
      val () = checkString "renderHtml golden" (viewGolden0, renderHtml counter 0)
      val () = checkString "renderHtml count=1"
                 ("<div class=\"counter\"><h1>Counter</h1><p id=\"count\">count: 1</p>"
                  ^ "<button id=\"dec\">-</button><button id=\"inc\">+</button></div>",
                  renderHtml counter 1)
      val () = checkString "renderPage golden document"
                 (pageGolden, renderPage { title = "Counter", css = styles } counter 0)

      (* ---- CSS cannot close its <style> element ---- *)
      val evil : Css.stylesheet =
        [ { selector = Css.Tag "p</style><b>"
          , decls = [("content", "'</style><script>x</script>'")] } ]
      val evilPage = renderPage { title = "t", css = evil } counter 0
      fun occurrences sub =
        let val n = String.size sub
        in List.length (List.filter (fn i => String.substring (evilPage, i, n) = sub)
                          (List.tabulate (String.size evilPage - n + 1, fn i => i))) end
      val () = checkInt "only one </style in the page" (1, occurrences "</style")
      val () = check "CSS </ is written <\\/"
                 (String.isSubstring "<style>p<\\/style><b> {\n  content: '<\\/style><script>x<\\/script>';\n}\n</style>"
                                     evilPage)

      (* ---- diffViews integrates sml-vdom ---- *)
      val () = section "diffViews"
      val () = checkString "diffViews 0 -> 1"
                 ("[UpdateText([1,0],\"count: 1\")]", patchesS (diffViews counter 0 1))
      val () = checkString "diffViews = Vdom.diff of views"
                 (patchesS (Vdom.diff (view counter 0) (view counter 2)),
                  patchesS (diffViews counter 0 2))

      (* ---- simulate drives the program via sml-signal ---- *)
      val () = section "simulate (sml-signal)"
      val trace = simulate counter [(1.0, Inc), (2.0, Inc), (3.0, Dec)] 5.0
      val () = checkIntList "model trace [0,1,2,1]" ([0, 1, 2, 1], trace)
      val () = checkIntList "simulate stops at tMax"
                 ([0, 1, 2], simulate counter [(1.0, Inc), (2.0, Inc), (3.0, Dec)] 2.0)

      (* ---- times at or before 0, ties, order, NaN ---- *)
      val () = checkIntList "message at 0.0: initial model still comes first"
                 ([0, 1], simulate counter [(0.0, Inc)] 5.0)
      val () = checkIntList "message before 0.0"
                 ([0, 1, 2], simulate counter [(~1.0, Inc), (1.0, Inc)] 5.0)
      val () = checkIntList "equal times: one entry, applied in list order"
                 ([0, 1, 2], simulate counter
                    [(2.0, Inc), (1.0, Inc), (1.0, Reset), (1.0, Inc)] 5.0)
      val () = checkIntList "no messages" ([0], simulate counter [] 5.0)
      val nan = let val inf = 1.0 / 0.0 in inf - inf end
      val () = check "NaN time raises Tea"
                 ((ignore (simulate counter [(3.0, Inc), (nan, Inc), (1.0, Inc)] 5.0); false)
                  handle Tea _ => true | _ => false)
      val () = checkIntList "NaN tMax admits no message"
                 ([0], simulate counter [(1.0, Inc), (2.0, Inc)] nan)

      (* ---- form-style error accumulation ---- *)
      val () = section "form validation"
      val (okModel, _) = run form [SetName "Ada", SetAge "30", Submit]
      val () = checkStringList "valid form has no errors" ([], #errors okModel)
      val (badAge, _) = run form [SetName "Ada", SetAge "x", Submit]
      val () = checkStringList "non-numeric age error"
                 (["age must be a number"], #errors badAge)
      val (empty, _) = run form [Submit]
      val () = checkStringList "empty form accumulates both errors"
                 (["name required", "age must be a number"], #errors empty)
    in
      ()
    end

  fun run () = (reset (); runAll (); Harness.run ())
end
