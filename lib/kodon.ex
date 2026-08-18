defmodule Kodon do
  @moduledoc """
  Kodon renders TEI-encoded texts and aligned markdown commentary as a
  three-column Phoenix site, and can build/serve a static export of it.

  Drop your TEI XML (with a `citeStructure` declared in `teiHeader`) and your
  commentary markdown (`key: value` frontmatter + `@urn:...` blocks) into
  directories, implement `Kodon.Site` to point at them, and use
  `Kodon.Texts`, `Kodon.Commentary`, `Kodon.Components.TextComponents`, and
  `Kodon.Components.ThreeColumnLayout` in your controllers/templates.

  See the README for the full walkthrough.
  """
end
