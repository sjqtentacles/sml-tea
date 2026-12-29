(* tea.sml -- The Elm Architecture in pure SML.

   The core is deliberately thin: `update` already carries all the logic, so
   `step` just applies it, `run` folds a message list, and `renderHtml` /
   `renderPage` lower the view to HTML with zero FFI. `diffViews` defers to
   `sml-vdom` and `simulate` takes its event order from `sml-signal`, so the whole stack is one
   consistent, deterministic, dual-compiler pipeline. *)

structure Tea :> TEA =
struct
  exception Tea of string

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

  (* A <style> element ends at the first "</style", even inside a CSS string.
     In CSS "\/" is an escaped "/", so writing every "</" as "<\/" keeps the
     strings' meaning and leaves nothing that looks like an end tag. *)
  fun styleSafe s =
    let
      fun go (#"<" :: #"/" :: rest, acc) = go (rest, #"/" :: #"\\" :: #"<" :: acc)
        | go (c :: rest, acc) = go (rest, c :: acc)
        | go ([], acc) = String.implode (List.rev acc)
    in go (String.explode s, []) end

  fun renderPage { title, css } prog model =
    let
      val styleText = styleSafe (Css.render css)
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
      val () =
        if List.exists (fn (t, _) => Real.isNan t) timed
        then raise Tea "simulate: message time is NaN" else ()
      (* sorted by time; messages with equal times keep their list order *)
      val events = Signal.occurrences (Signal.fromList timed)
      (* m: model so far, not yet in acc; one entry per distinct time *)
      fun go ([], m, acc) = List.rev (m :: acc)
        | go ((t, msg) :: rest, m, acc) =
            if not (t <= tMax) then List.rev (m :: acc)    (* also a NaN tMax *)
            else sameTime (t, rest, #1 ((#update prog) msg m), m :: acc)
      and sameTime (t, rest as (t', msg) :: rest', m, acc) =
            if Real.== (t, t') then
              sameTime (t, rest', #1 ((#update prog) msg m), acc)
            else go (rest, m, acc)
        | sameTime (_, [], m, acc) = go ([], m, acc)
    in
      go (events, initModel, [])
    end
end
