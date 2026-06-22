(* tea.sml -- The Elm Architecture in pure SML.

   The core is deliberately thin: `update` already carries all the logic, so
   `step` just applies it, `run` folds a message list, and `renderHtml` /
   `renderPage` lower the view to HTML with zero FFI. `diffViews` defers to
   `sml-vdom` and `simulate` defers to `sml-signal`, so the whole stack is one
   consistent, deterministic, dual-compiler pipeline. *)

structure Tea :> TEA =
struct
  datatype 'msg cmd =
      NoCmd
    | Emit of 'msg
    | HttpGet of { url : string, onOk : string -> 'msg }
    | Batch of 'msg cmd list

  datatype 'msg sub =
      NoSub
    | OnTick of real * (real -> 'msg)
    | OnInput of string * (string -> 'msg)

  type ('model, 'msg) program =
    { init   : 'model * 'msg cmd list
    , update : 'msg -> 'model -> 'model * 'msg cmd list
    , view   : 'model -> Html.node
    , subs   : 'model -> 'msg sub list }

  fun step (prog : ('model, 'msg) program) msg model = (#update prog) msg model

  fun run (prog : ('model, 'msg) program) msgs =
    let
      val (initModel, initCmds) = #init prog
      fun go ([], m, acc) = (m, acc)
        | go (msg :: rest, m, acc) =
            let val (m', cmds) = (#update prog) msg m
            in go (rest, m', acc @ cmds) end
    in go (msgs, initModel, initCmds) end

  fun view (prog : ('model, 'msg) program) model = (#view prog) model

  fun renderHtml prog model = Html.render (view prog model)

  fun renderPage { title, css } prog model =
    let
      val styleText = Css.render css
      val head =
        Html.el "head" []
          [ Html.void "meta" [("charset", "utf-8")]
          , Html.el "title" [] [Html.text title]
          , Html.el "style" [] [Html.raw styleText] ]
      val body = Html.el "body" [] [ view prog model ]
    in
      Html.document (Html.el "html" [] [head, body])
    end

  fun diffViews prog a b = Vdom.diff (view prog a) (view prog b)

  fun subscriptions (prog : ('model, 'msg) program) model = (#subs prog) model

  fun simulate (prog : ('model, 'msg) program) timed tMax =
    let
      val (initModel, _) = #init prog
      val events = Signal.fromList timed
      fun fold (msg, m) = #1 ((#update prog) msg m)
      val modelSig = Signal.foldp fold initModel events
    in
      Signal.runUntil tMax modelSig
    end
end
