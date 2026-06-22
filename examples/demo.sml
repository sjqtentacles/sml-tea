(* demo.sml - a small Elm-style counter app, server-side rendered with ZERO FFI.

   Writes the full styled HTML document to assets/app.html (byte-identical on
   MLton and Poly/ML) and prints the sml-vdom patch list for one state
   transition - exactly what a client runtime would apply to the live DOM. *)

open Tea
open Html

datatype msg = Inc | Dec | Reset

fun viewModel n =
  el "main" [("class", "app")]
    [ el "h1" [] [text "sml-tea counter"]
    , el "p" [("class", "value")] [text (Int.toString n)]
    , el "div" [("class", "row")]
        [ el "button" [("id", "dec"), ("class", "btn")] [text "-"]
        , el "button" [("id", "reset"), ("class", "btn")] [text "reset"]
        , el "button" [("id", "inc"), ("class", "btn")] [text "+"] ] ]

val app : (int, msg) Tea.program =
  { init = (0, [])
  , update = fn m => fn n =>
      (case m of Inc => (n + 1, []) | Dec => (n - 1, []) | Reset => (0, []))
  , view = viewModel
  , subs = fn _ => [] }

(* A typed stylesheet via sml-css. *)
val styles : Css.stylesheet =
  [ { selector = Css.Tag "body"
    , decls = [ ("font-family", "system-ui, sans-serif")
              , ("background", Css.rgb (245, 247, 250))
              , ("color", Css.rgb (34, 34, 34)) ] }
  , { selector = Css.Class "app"
    , decls = [ ("max-width", Css.px 320.0)
              , ("margin", "40px auto")
              , ("text-align", "center") ] }
  , { selector = Css.Class "value"
    , decls = [ ("font-size", Css.px 48.0), ("margin", Css.px 16.0) ] }
  , { selector = Css.Group [Css.Class "btn"]
    , decls = [ ("padding", Css.px 8.0 ^ " " ^ Css.px 16.0)
              , ("margin", Css.px 4.0)
              , ("border", "none")
              , ("border-radius", Css.px 6.0)
              , ("background", Css.rgb (0, 119, 204))
              , ("color", "#ffffff")
              , ("cursor", "pointer") ] }
  ]

(* Server-side render the initial page: pure, zero FFI. *)
val pageHtml = renderPage { title = "sml-tea counter", css = styles } app 3

val () =
  let val os = TextIO.openOut "assets/app.html"
  in TextIO.output (os, pageHtml); TextIO.closeOut os end

(* The efficient client update: the patches between count 3 and count 4. *)
val patches = diffViews app 3 4

fun pathS p = "[" ^ String.concatWith "," (List.map Int.toString p) ^ "]"
fun patchS (Vdom.Replace (p, n)) = "Replace " ^ pathS p ^ " " ^ Html.render n
  | patchS (Vdom.UpdateText (p, s)) = "UpdateText " ^ pathS p ^ " \"" ^ s ^ "\""
  | patchS (Vdom.SetAttr (p, (k, v))) = "SetAttr " ^ pathS p ^ " " ^ k ^ "=\"" ^ v ^ "\""
  | patchS (Vdom.RemoveAttr (p, k)) = "RemoveAttr " ^ pathS p ^ " " ^ k
  | patchS (Vdom.InsertChild (p, i, n)) =
      "InsertChild " ^ pathS p ^ " @" ^ Int.toString i ^ " " ^ Html.render n
  | patchS (Vdom.RemoveChild (p, i)) = "RemoveChild " ^ pathS p ^ " @" ^ Int.toString i

val () = print "sml-tea demo - server-side rendered counter app\n\n"
val () = print ("wrote assets/app.html (" ^ Int.toString (String.size pageHtml)
                ^ " bytes)\n\n")
val () = print "vdom patches for count 3 -> 4 (what the client would apply):\n"
val () = List.app (fn p => print ("  " ^ patchS p ^ "\n")) patches
