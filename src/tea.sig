(* tea.sig

   The Elm Architecture (Model-View-Update) in pure Standard ML.

   A `program` bundles `init` / `update` / `view` / `subs`. `update` is a pure
   `msg -> model -> model * cmd list`; `view` emits an `sml-html` tree (styled
   with `sml-css`); `subs` declares external event sources. Commands and
   subscriptions are PURE DATA - descriptions of effects, never executed inside
   the core - so the whole architecture is deterministic and dual-compiler.

   The headline is ZERO-FFI server-side rendering: `renderHtml` runs the view to
   an HTML string with no I/O whatsoever, and `renderPage` wraps it in a full
   document with a `sml-css` stylesheet. Efficient client re-renders are
   expressed as `sml-vdom` patches via `diffViews`. (An impure browser runtime
   that applies those patches, `sml-tea-client`, is a separate DEFERRED tool;
   SSR is fully functional without it.)

   `simulate` drives a program from a timestamped message stream, ordered as an
   `sml-signal` event stream, yielding a deterministic model trace. *)

signature TEA =
sig
  exception Tea of string

  (* A command: a pure description of an effect for an external runtime to
     perform. Never executed by the pure core. *)
  datatype 'msg cmd =
      NoCmd
    | Emit of 'msg                                  (* feed a msg back to update *)
    | HttpGet of { url : string, onOk : string -> 'msg }
    | Batch of 'msg cmd list

  (* A subscription: a pure description of an external event source. *)
  datatype 'msg sub =
      NoSub
    | OnTick of real * (real -> 'msg)               (* a periodic timer *)
    | OnInput of string * (string -> 'msg)          (* an input field by id *)

  type ('model, 'msg) program =
    { init   : 'model * 'msg cmd list
    , update : 'msg -> 'model -> 'model * 'msg cmd list
    , view   : 'model -> Html.node
    , subs   : 'model -> 'msg sub list }

  (* Fold a single message into the model, collecting its commands. *)
  val step : ('model, 'msg) program -> 'msg -> 'model -> 'model * 'msg cmd list

  (* Fold a sequence of messages from the program's initial model; returns the
     final model and the commands emitted along the way (in order). *)
  val run : ('model, 'msg) program -> 'msg list -> 'model * 'msg cmd list

  (* The program's view tree / its rendered HTML for a model (zero FFI). *)
  val view       : ('model, 'msg) program -> 'model -> Html.node
  val renderHtml : ('model, 'msg) program -> 'model -> string

  (* A complete HTML document: <html><head><title/><style/></head><body/></html>
     with the given stylesheet inlined. Every "</" in the CSS is written as
     the equivalent CSS escape "<\/", so no selector or value can close the
     <style> element. Pure, deterministic SSR. *)
  val renderPage :
    { title : string, css : Css.stylesheet }
    -> ('model, 'msg) program -> 'model -> string

  (* The vdom patch list between two model states' views (efficient re-render).
     Equal to `Vdom.diff (view p a) (view p b)`. *)
  val diffViews : ('model, 'msg) program -> 'model -> 'model -> Vdom.patch list

  (* The subscriptions active for a model (pure data). *)
  val subscriptions : ('model, 'msg) program -> 'model -> 'msg sub list

  (* Drive the program with timestamped messages and return the deterministic
     model trace up to `tMax`: the initial model followed by the model after
     each distinct message time <= tMax. Times may be zero or negative;
     messages with the same time are applied in list order and give one entry.
     Commands are not executed. Raises `Tea` if a message time is NaN; a NaN
     `tMax` admits no message. *)
  val simulate :
    ('model, 'msg) program -> (real * 'msg) list -> real -> 'model list
end
