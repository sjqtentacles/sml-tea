# sml-tea

[![CI](https://github.com/sjqtentacles/sml-tea/actions/workflows/ci.yml/badge.svg)](https://github.com/sjqtentacles/sml-tea/actions/workflows/ci.yml)

**The Elm Architecture in pure Standard ML** — Model · View · Update with
**zero-FFI server-side rendering**. A `program` is `init` / `update` / `view` /
`subs`; `update` is a pure `msg -> model -> model * cmd list`, `view` emits an
[`sml-html`](https://github.com/sjqtentacles/sml-html) tree styled with
[`sml-css`](https://github.com/sjqtentacles/sml-css), efficient re-renders are
[`sml-vdom`](https://github.com/sjqtentacles/sml-vdom) patches, and
subscriptions are driven by [`sml-signal`](https://github.com/sjqtentacles/sml-signal).

Commands and subscriptions are **pure data** — descriptions of effects, never
executed inside the core — so the whole architecture is deterministic and
**byte-identical** on **MLton** and **Poly/ML**. The headline is SSR with **no
I/O at all**: `renderHtml` / `renderPage` turn a model into an HTML string
deterministically.

> **Scope:** this is the pure, zero-FFI / SSR path. The browser client runtime
> (`sml-tea-client`) — a thin JS/DOM tool that would apply `sml-vdom` patches to
> a live DOM and is therefore impure — is **deferred and out of scope**. SSR is
> fully functional without it; `diffViews` already produces exactly the patch
> list such a runtime would apply.

## API

```sml
structure Tea : sig
  exception Tea of string

  datatype 'msg cmd =
      NoCmd | Emit of 'msg
    | HttpGet of { url : string, onOk : string -> 'msg }
    | Batch of 'msg cmd list

  datatype 'msg sub =
      NoSub | OnTick of real * (real -> 'msg) | OnInput of string * (string -> 'msg)

  type ('model, 'msg) program =
    { init   : 'model * 'msg cmd list
    , update : 'msg -> 'model -> 'model * 'msg cmd list
    , view   : 'model -> Html.node
    , subs   : 'model -> 'msg sub list }

  val step          : ('model,'msg) program -> 'msg -> 'model -> 'model * 'msg cmd list
  val run           : ('model,'msg) program -> 'msg list -> 'model * 'msg cmd list
  val view          : ('model,'msg) program -> 'model -> Html.node
  val renderHtml    : ('model,'msg) program -> 'model -> string          (* zero-FFI SSR *)
  val renderPage    : { title : string, css : Css.stylesheet }
                      -> ('model,'msg) program -> 'model -> string
  val diffViews     : ('model,'msg) program -> 'model -> 'model -> Vdom.patch list
  val subscriptions : ('model,'msg) program -> 'model -> 'msg sub list
  val simulate      : ('model,'msg) program -> (real * 'msg) list -> real -> 'model list
end
```

### Determinism & purity

- **Effects as data.** `update` returns `cmd`s and `subs` returns `sub`s; both
  are inert descriptions. The pure core never performs I/O, so `renderHtml` is a
  total function of the model.
- **SSR is render-pure.** Producing the HTML string needs zero FFI. (Pushing
  those bytes over a socket is the job of the pre-existing impure `sml-serve`
  edge — acknowledged, not re-solved here.)
- **`simulate` via sml-signal.** A timestamped message stream is put in time
  order as a `Signal` event stream (ties keep list order) and folded into a
  trace: the initial model, then the model after each distinct message time up
  to `tMax`. A NaN time raises `Tea`. The trace is identical on both compilers.
- **The stylesheet stays in its element.** `renderPage` writes every `</` in the
  CSS as the equivalent CSS escape `<\/`, so no selector or value can close the
  `<style>` element.

### Example

```sml
open Tea open Html
datatype msg = Inc | Dec | Reset

val app : (int, msg) Tea.program =
  { init = (0, [])
  , update = fn m => fn n =>
      (case m of Inc => (n+1, []) | Dec => (n-1, []) | Reset => (0, []))
  , view = fn n => el "p" [("id","count")] [text (Int.toString n)]
  , subs = fn _ => [] }

val (final, _) = run app [Inc, Inc, Dec]     (* final = 1 *)
val html = renderHtml app final              (* "<p id=\"count\">1</p>" *)
val patches = diffViews app 1 2              (* [UpdateText ([0], "2")] *)
```

Running [`examples/demo.sml`](examples/demo.sml) with `make example` server-side
renders a styled counter app to [`assets/app.html`](assets/app.html)
(byte-identical on both compilers) and prints the patch list for one transition:

```
vdom patches for count 3 -> 4 (what the client would apply):
  UpdateText [1,0] "4"
```

The rendered [`assets/app.html`](assets/app.html) is a complete document with the
`sml-css` stylesheet inlined:

```html
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>sml-tea counter</title><style>body {
  font-family: system-ui, sans-serif;
  background: rgb(245, 247, 250);
  color: rgb(34, 34, 34);
}
/* ... */
</style></head><body><main class="app"><h1>sml-tea counter</h1>
<p class="value">3</p><div class="row"><button id="dec" class="btn">-</button>
<button id="reset" class="btn">reset</button>
<button id="inc" class="btn">+</button></div></main></body></html>
```

## Build & test

Requires [MLton](http://mlton.org/) and/or [Poly/ML](https://polyml.org/).

```sh
make test        # build + run the suite under MLton
make test-poly   # run the suite under Poly/ML
make all-tests   # both
make example     # build + run the demo (writes assets/app.html)
make clean
```

## Installing with smlpkg

```sh
smlpkg add github.com/sjqtentacles/sml-tea
smlpkg sync
```

Reference `src/tea.mlb` from your own `.mlb` (MLton / MLKit), or feed
`test/sources.mlb` to `tools/polybuild` (Poly/ML).

## Layout

```
sml.pkg                                       smlpkg manifest
Makefile                                      MLton + Poly/ML targets
.github/workflows/ci.yml                      CI: MLton + Poly/ML (Variant A)
src/
  tea.sig        TEA signature
  tea.sml        Model-View-Update core + SSR
  tea.mlb        library basis (vendors vdom + css + signal)
lib/github.com/sjqtentacles/                  vendored deps (byte-identical)
  sml-vdom/      virtual-DOM diff/patch
  sml-css/       typed CSS model
  sml-signal/    pure FRP (subscriptions / simulate)
  sml-html/      HTML AST + safe rendering
  sml-buffer/    string buffer (transitive)
examples/
  demo.sml       SSR counter app -> assets/app.html
test/
  harness.sml    shared assertion harness
  test.sml       update/SSR/diffViews/subs/simulate/form vectors (29 checks)
  entry.sml / main.sml
tools/polybuild  Poly/ML build wrapper
```

## Tests

29 deterministic checks: the counter update algebra and `run` fold; commands and
subscriptions as pure data (`HttpGet` url + `onOk`, `OnTick`); golden zero-FFI
SSR via `renderHtml` and a full styled `renderPage` document; `diffViews`
integration with `sml-vdom`; a `sml-signal`-driven model trace via `simulate`;
CSS that tries to close its `<style>` element; and form-style error accumulation
in the model. Run `make all-tests` to verify
identical output under both compilers.

## License

MIT. See [LICENSE](LICENSE).
