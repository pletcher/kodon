# Kodon

Kodon renders TEI-encoded texts alongside aligned markdown commentary as a
three-column Phoenix site (navigation, text, commentary), and can build/serve
a static export of it. Drop in your own TEI XML and commentary markdown,
implement one small callback module, and you have a working site.

## Installation

```elixir
def deps do
  [
    {:kodon, path: "../kodon"} # or git:, or a Hex version once published
  ]
end
```

## 1. Implement `Kodon.Site`

Every Kodon function takes a site module — a small behaviour telling Kodon
where your content lives and how your Phoenix app is wired up:

```elixir
defmodule MyAppWeb.Site do
  @behaviour Kodon.Site

  @impl true
  def tei_dir, do: Path.join(:code.priv_dir(:my_app), "static/tei/data")

  @impl true
  def commentary_dir, do: Path.join(:code.priv_dir(:my_app), "static/commentary")

  @impl true
  def collections, do: ["tlg0033.tlg001", "tlg0033.tlg002"]

  @impl true
  def endpoint, do: MyAppWeb.Endpoint

  @impl true
  def router, do: MyAppWeb.Router

  @impl true
  def extra_routes, do: ["/", "/about"]
end
```

## 2. Drop in your TEI

`tei_dir` should contain one directory per author, each with one directory
per work, each holding one or more `<work_id>.<version>.xml` files — the same
`data/<author>/<work>/<author>.<work>.<version>.xml` layout used by Perseus's
[`canonical-greekLit`](https://github.com/PerseusDL/canonical-greekLit)
corpus. `collections` above names the `<author>.<work>` ids to expose, in
display order.

Kodon does **not** infer citable structure from any particular element type
or `@type` value (there's no universal convention across corpora for what
marks a "book" vs. a "poem" vs. a "chapter" — or even whether a citable unit
is a `<div>` at all, rather than an `<l>` or something else). Instead it
reads your TEI file's own citation hierarchy from a `citeStructure`
declaration in `teiHeader`, using real XPath — evaluated relative to
whatever the parent level just resolved to, exactly the way `citeStructure`
is meant to work:

```xml
<refsDecl n="CTS" xml:id="CTS">
  <citeStructure match="/TEI/text/body" use="@xml:base">
    <citeStructure unit="poem" delim=":" match="div[@type='textpart']" use="@n"/>
  </citeStructure>
</refsDecl>
```

- The outermost `citeStructure` is an anchor and never produces a citable
  node itself.
- Each nested `citeStructure` is one level of your citation hierarchy:
  `unit` names the level (used to build labels like "Poem 1" or "Book 3"),
  `match` is XPath identifying matching elements (relative to the parent
  level's match — a bare element step, `l` or `div[@type='book']`, doesn't
  need a namespace prefix; it's rewritten to a `local-name()` test
  automatically, and it can reach any depth: `.//l` for lines nested inside
  `<sp>` speeches, not just direct children), `use` is XPath computing the
  citation value (usually `@n`, but it can be any expression —
  `concat((.//l)[1]/@n, '-', (.//l)[last()]/@n)` to compute a range value
  for a wrapping element from its first/last matching descendant, a common
  real-world pattern for e.g. citing a tragedy by scene — Kodon rewrites the
  `(...)/@attr` part of that idiom to a form its XPath engine can actually
  evaluate, so you can write it the natural way), and `delim` is the
  separator prepended before that value.
- **A citable unit can be any element** — a `<div>`, an `<l>`, anything your
  `match` names. A drama cited by line, with no book/scene/act division at
  all, just declares one level: `<citeStructure unit="line" delim=":"
  match="l" use="@n"/>`.
- Levels nest as a single linear chain — e.g. `book` → `section`, or just
  `poem`/`line` on its own.
- **Ranges** (`"...:280-283"`) work even for a flat, wrapper-less level like
  that drama example: if no single element's `use` value exactly matches the
  requested passage, Kodon looks for two elements at that level whose values
  match the range's start and end, and resolves to everything between and
  including them, in document order — so interstitial elements a bare
  `match="l"` wouldn't itself select (a `<stage>` direction or `<speaker>`
  tag between two lines) are still included in what renders.

The document's base (work) URN comes from `<body xml:base="...">` — the
convention real CTS-conformant corpora (e.g. Perseus's `canonical-greekLit`)
already use, so files sourced from there typically need no change here — or,
for hand-authored TEI that predates that, a `<div type="edition">`/
`<div type="translation">` wrapper's `n` attribute.

A document with no `citeStructure` still parses, but exposes no per-level
structure or table of contents. If you're starting from TEI that predates
`citeStructure` (older `cRefPattern` declarations, or none at all), add a
`citeStructure` block to `refsDecl`; you usually don't need to touch the
body markup itself.

## 3. Drop in your commentary

`commentary_dir` should contain one markdown file per contributor (or
however you want to split them up). Each file starts with `key: value`
frontmatter applying to every comment in the file, then one or more comment
blocks separated by a bare `---` line:

```markdown
author: A. Scholar
shortname: AS
---
@urn:cts:greekLit:tlg0033.tlg001:1.1-1.4
:citation_urn: urn:cts:greekLit:tlg0033.tlg001:1.1-1.4
A comment in **markdown**, about lines 1 through 4 of text 1.
---
@urn:cts:greekLit:tlg0033.tlg001:2
:citation_urn: urn:cts:greekLit:tlg0033.tlg001:2
:contributors: J. Reader, K. Editor
Another comment, about text 2 as a whole.
```

Each block starts with a `@urn:...` line naming the passage it annotates,
optionally followed by more `:key: value` metadata lines (`:citation_urn:`
is used for display; `:contributors:` adds extra authors), then the markdown
body.

## 4. Wire it into your app

```elixir
# router.ex
get "/:cts_urn", MyAppWeb.PassageController, :show

# passage_controller.ex
def show(conn, %{"cts_urn" => full_urn}) do
  partial_urn = String.replace_leading(full_urn, "urn:cts:greekLit:", "")

  case Kodon.Texts.get_text(MyAppWeb.Site, partial_urn) do
    {:ok, text} ->
      comments = Kodon.Commentary.get_comments_for_text(MyAppWeb.Site, partial_urn)
      collections = Kodon.Texts.collections(MyAppWeb.Site)
      render(conn, :show, text: text, comments: comments, collections: collections)

    :error ->
      conn |> put_status(:not_found) |> put_view(MyAppWeb.ErrorHTML) |> render(:"404")
  end
end
```

```heex
{# passage_html/show.html.heex #}
<.three_column>
  <:nav>
    <.nav_collection :for={collection <- @collections} collection={collection} current_urn={@text.urn} />
  </:nav>
  <:text>
    <.text_container :for={element <- @text.elements} element={element} />
  </:text>
  <:commentary :for={comment <- @comments}>
    <.commentary_card comment={comment} />
  </:commentary>
</.three_column>
```

Import `Kodon.Components.TextComponents` and `Kodon.Components.ThreeColumnLayout`
in your `my_app_web.ex`'s `html_helpers` block alongside your other component
imports.

## 5. Build and serve a static export

In a thin `Mix.Tasks.GenerateStatic` in your own app (needs to run in an env
where your endpoint's dev-only plugs — code reloader, live reload — are
compiled out; see `MyAppWeb.Endpoint`'s config):

```elixir
defmodule Mix.Tasks.GenerateStatic do
  use Mix.Task
  @preferred_cli_env :static

  def run(_) do
    Mix.Task.run("app.start")
    Kodon.StaticSite.generate(MyAppWeb.Site)
  end
end
```

```elixir
defmodule Mix.Tasks.ServeStatic do
  use Mix.Task

  def run(args) do
    port = case args do
      [p | _] -> String.to_integer(p)
      [] -> 4001
    end

    Kodon.StaticSite.serve(MyAppWeb.Site, port: port)
  end
end
```
