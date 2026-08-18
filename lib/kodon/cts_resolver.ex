defmodule Kodon.CTSResolver do
  @moduledoc """
  Resolves CTS-style passage citations against a TEI document's own
  `citeStructure` declaration, using real (context-relative) XPath — not a
  fixed element-type assumption, and not a hand-rolled selector language.

  ## How citeStructure is read

  A document declares its citation hierarchy once, in `teiHeader`:

      <refsDecl n="CTS" xml:id="CTS">
        <citeStructure match="/TEI/text/body" use="@xml:base">
          <citeStructure unit="poem" delim=":" match="div[@type='textpart']" use="@n"/>
        </citeStructure>
      </refsDecl>

  The outermost `citeStructure` is an anchor and never produces a citable
  node itself — only its nested children are real citation levels. Each
  level's `match` and `use` are evaluated as XPath *relative to whatever the
  parent level just resolved to* (the edition/translation div at the root),
  so a level can target any element type — a `<div>`, an `<l>`, anything —
  not just divs. `use` can be arbitrary XPath too, not just `@attr`: nothing
  stops it from being `concat(l[1]/@n, '-', l[last()]/@n)` to compute a
  range value for a wrapping element.

  Bare element-name steps in `match`/`use` (`div`, `l`, not `tei:div`) are
  automatically rewritten to `*[local-name()='name']` before evaluation, so
  authors don't need to know or bind the document's actual (often default,
  unprefixed) namespace.

  ## Two entry points, one traversal

  `resolve/2` and `toc/1` are both built on the same underlying walk: at
  each level, evaluate `match` against the current context to get
  candidates, evaluate `use` on each candidate to get its citation value,
  and recurse into that candidate's own children for the next level down.
  `resolve/2` follows one specific token path; `toc/1` runs the same walk
  over every candidate at every level to build the full nested table of
  contents declaratively — neither re-implements "how do I walk a level".
  """

  require Record
  Record.defrecordp(:xmlElement, Record.extract(:xmlElement, from_lib: "xmerl/include/xmerl.hrl"))

  Record.defrecordp(
    :xmlAttribute,
    Record.extract(:xmlAttribute, from_lib: "xmerl/include/xmerl.hrl")
  )

  Record.defrecordp(:xmlText, Record.extract(:xmlText, from_lib: "xmerl/include/xmerl.hrl"))

  defmodule CiteLevel do
    @moduledoc "One level of a document's citeStructure hierarchy."

    @type t :: %__MODULE__{
            match: String.t(),
            use: String.t(),
            unit: String.t() | nil,
            delim: String.t(),
            children: [t()]
          }

    defstruct [:match, :use, :unit, delim: ".", children: []]
  end

  # Mirrors the Python reference's _BARE_ELEMENT/_QUOTE: rewrite bare element
  # steps (not preceded by ":", "@", or a word char; not followed by a word
  # char, "-", ":", or "(" — i.e. not an attribute name, namespace-prefixed
  # name, or function call) to a local-name() test, skipping anything inside
  # quoted string literals.
  @quote_regex ~r/(["'][^"']*["'])/
  @bare_element_regex ~r/(?<![:\w@])([A-Za-z_][A-Za-z0-9_\-]*)(?![\w\-:(])/

  # --- Public API ---

  @doc """
  Returns the document's citeStructure levels (its outermost wrapper's
  children), or `[]` if none is declared.
  """
  @spec cite_levels(tuple()) :: [CiteLevel.t()]
  def cite_levels(dom) do
    case xpath_one(dom, "//*[local-name()='refsDecl'][@n='CTS']/*[local-name()='citeStructure']") do
      nil -> []
      root -> root |> child_cite_structures() |> Enum.map(&build_level/1)
    end
  end

  @doc """
  Resolves a passage citation (the part of a CTS URN after the work
  version, e.g. `"5"`, `"1.2"`, or `"280-283"`) against `dom`.

  Returns `{:ok, unit, elements}` (a list, since a range resolves to more
  than one element) or `:error`.
  """
  @spec resolve(tuple(), String.t()) :: {:ok, String.t() | nil, [tuple()]} | :error
  def resolve(dom, passage) do
    case find_edition(dom) do
      nil -> :error
      edition -> resolve_passage(passage, cite_levels(dom), edition)
    end
  end

  @doc """
  Returns the document's base (work) URN — the edition/translation div's
  `n` attribute — or `nil` if there is none.
  """
  @spec base_urn(tuple()) :: String.t() | nil
  def base_urn(dom) do
    case find_edition(dom) do
      nil -> nil
      edition -> edition_urn(edition)
    end
  end

  @doc """
  Returns the document's title — the first `<head>` that's a direct child of
  the edition/translation div — as an xmerl element, or `nil` if there is
  none. Callers typically render this via `Kodon.TEIParser.to_element/2` and
  `base_text/1`.
  """
  @spec title_element(tuple()) :: tuple() | nil
  def title_element(dom) do
    case find_edition(dom) do
      nil -> nil
      edition -> xpath_one(edition, "*[local-name()='head']")
    end
  end

  @doc """
  Builds the full nested table of contents by walking `citeStructure`
  declaratively: every candidate at every level, each with its full URN and
  its own `subpassages`.

  Returns `[]` if the document has no edition/translation div or no
  citeStructure.
  """
  @spec toc(tuple()) :: [map()]
  def toc(dom) do
    case find_edition(dom) do
      nil ->
        []

      edition ->
        base = edition_urn(edition)
        toc_levels(cite_levels(dom), edition, "", base)
    end
  end

  # --- Resolution ---

  defp resolve_passage(_passage, [], _context), do: :error

  defp resolve_passage(passage, cs_list, context) do
    Enum.find_value(cs_list, :error, fn cs ->
      case resolve_with_cs(passage, cs, context) do
        :error -> nil
        ok -> ok
      end
    end)
  end

  defp resolve_with_cs(passage, %CiteLevel{children: children} = cs, context) do
    {token, rest} = split_token(passage, children)
    candidates = match_candidates(cs, context)

    case find_by_value(candidates, cs, token) do
      nil ->
        if children == [] do
          resolve_range(candidates, cs, token, context)
        else
          :error
        end

      matched ->
        if rest do
          resolve_passage(rest, children, matched)
        else
          {:ok, cs.unit, [matched]}
        end
    end
  end

  defp split_token(passage, []), do: {passage, nil}

  defp split_token(passage, [%CiteLevel{delim: delim} | _]) do
    case String.split(passage, delim, parts: 2) do
      [token, rest] -> {token, rest}
      [token] -> {token, nil}
    end
  end

  defp find_by_value(candidates, cs, token) do
    Enum.find(candidates, fn cand -> use_value(cs, cand) == token end)
  end

  # A citeStructure level with no wrapping element to hang a computed range
  # value on (e.g. drama lines directly under the edition, no scene div)
  # falls back to spanning two individually-matched candidates: split the
  # token on "-", find the candidate whose own value equals each side, and
  # return every sibling element between and including them, in document
  # order — not just the matched candidates, so interstitial elements a
  # `match` wouldn't select (e.g. <stage>/<speaker> between <l>s in a
  # range of drama lines) are still included in what gets rendered.
  defp resolve_range(candidates, cs, token, context) do
    with [start_tok, end_tok] <- String.split(token, "-", parts: 2),
         values <- Enum.map(candidates, &use_value(cs, &1)),
         start_index when not is_nil(start_index) <- Enum.find_index(values, &(&1 == start_tok)),
         end_index when not is_nil(end_index) <- Enum.find_index(values, &(&1 == end_tok)),
         true <- end_index >= start_index do
      start_el = Enum.at(candidates, start_index)
      end_el = Enum.at(candidates, end_index)
      {:ok, cs.unit, siblings_between(context, start_el, end_el)}
    else
      _ -> :error
    end
  end

  defp siblings_between(context, start_el, end_el) do
    elements =
      context
      |> xmlElement(:content)
      |> Enum.filter(&match?(xmlElement(), &1))

    start_pos = Enum.find_index(elements, &(&1 == start_el))
    end_pos = Enum.find_index(elements, &(&1 == end_el))
    Enum.slice(elements, start_pos..end_pos)
  end

  # --- Table of contents ---

  defp toc_levels(cs_list, context, prefix, base) do
    Enum.flat_map(cs_list, fn cs ->
      candidates = match_candidates(cs, context)

      candidates
      |> Enum.with_index(1)
      |> Enum.map(fn {cand, idx} ->
        value = use_value(cs, cand)
        suffix = prefix <> cs.delim <> value
        label_value = if value == "", do: to_string(idx), else: value

        %{
          label: String.trim("#{unit_label(cs.unit)} #{label_value}"),
          subtype: cs.unit,
          n: value,
          urn: base <> suffix,
          subpassages: toc_levels(cs.children, cand, suffix, base)
        }
      end)
    end)
  end

  defp unit_label(nil), do: ""
  defp unit_label(unit), do: String.capitalize(unit)

  # --- citeStructure parsing ---

  defp child_cite_structures(el) do
    xpath(el, "*[local-name()='citeStructure']")
  end

  defp build_level(cs_element) do
    attrs = attrs_map(xmlElement(cs_element, :attributes))

    %CiteLevel{
      match: attrs["match"] || "",
      use: attrs["use"] || "@n",
      unit: attrs["unit"],
      delim: attrs["delim"] || ".",
      children: cs_element |> child_cite_structures() |> Enum.map(&build_level/1)
    }
  end

  # --- XPath evaluation ---

  defp find_edition(dom) do
    xpath_one(dom, "//*[local-name()='div'][@type='edition' or @type='translation']")
  end

  defp edition_urn(edition), do: attrs_map(xmlElement(edition, :attributes))["n"]

  defp match_candidates(%CiteLevel{match: match_expr}, context) do
    xpath(context, rewrite_bare_elements(match_expr))
  end

  defp use_value(%CiteLevel{use: use_expr}, element) do
    xpath_string(rewrite_bare_elements(use_expr), element) || ""
  end

  defp xpath(context, expr) do
    :xmerl_xpath.string(String.to_charlist(expr), context)
  end

  defp xpath_one(context, expr) do
    case xpath(context, expr) do
      [first | _] -> first
      _ -> nil
    end
  end

  defp xpath_string(expr, context) do
    case xpath(context, expr) do
      {:xmlObj, :string, value} -> IO.chardata_to_string(value)
      {:xmlObj, :number, value} -> format_number(value)
      {:xmlObj, :boolean, value} -> to_string(value)
      [node | _] -> node_string_value(node)
      [] -> nil
    end
  end

  defp node_string_value(xmlAttribute(value: v)), do: IO.chardata_to_string(v)
  defp node_string_value(xmlText(value: v)), do: IO.chardata_to_string(v)

  defp node_string_value(xmlElement(content: content)) do
    content |> Enum.map(&node_string_value/1) |> Enum.join()
  end

  defp format_number(n) when is_float(n) and n == trunc(n), do: Integer.to_string(trunc(n))
  defp format_number(n) when is_float(n), do: Float.to_string(n)
  defp format_number(n), do: Integer.to_string(n)

  defp attrs_map(attrs) do
    Enum.into(attrs, %{}, fn a ->
      {to_string(xmlAttribute(a, :name)), IO.chardata_to_string(xmlAttribute(a, :value))}
    end)
  end

  defp rewrite_bare_elements(expr) do
    @quote_regex
    |> Regex.split(expr, include_captures: true)
    |> Enum.with_index()
    |> Enum.map(fn
      {part, i} when rem(i, 2) == 0 ->
        Regex.replace(@bare_element_regex, part, "*[local-name()='\\1']")

      {part, _i} ->
        part
    end)
    |> Enum.join()
  end
end
