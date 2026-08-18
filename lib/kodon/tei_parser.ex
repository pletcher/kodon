defmodule Kodon.TEIParser do
  @moduledoc """
  Parses TEI XML into an xmerl DOM, and converts arbitrary already-resolved
  subtrees into simple `%Element{}`/`%TextRun{}` structs for rendering.

  This module deliberately knows nothing about `citeStructure` or citation
  resolution — that lives in `Kodon.CTSResolver`, which walks the DOM this
  module produces using real XPath. Keeping the two separate means citable
  units aren't limited to any particular element shape (a `<div>`, an `<l>`,
  anything `citeStructure` names) — this module just parses and renders.
  """

  require Record
  Record.defrecordp(:xmlElement, Record.extract(:xmlElement, from_lib: "xmerl/include/xmerl.hrl"))
  Record.defrecordp(:xmlText, Record.extract(:xmlText, from_lib: "xmerl/include/xmerl.hrl"))

  Record.defrecordp(
    :xmlAttribute,
    Record.extract(:xmlAttribute, from_lib: "xmerl/include/xmerl.hrl")
  )

  alias Kodon.Tokenizer

  defmodule Element do
    @moduledoc """
    An inline element in a TEI document (e.g. `<p>`, `<note>`, `<l>`),
    converted from an xmerl DOM subtree.
    """

    @type t :: %__MODULE__{
            tagname: String.t(),
            attrs: %{String.t() => String.t()},
            children: [t() | Kodon.TEIParser.TextRun.t()],
            index: non_neg_integer(),
            urn: String.t() | nil
          }

    defstruct [:tagname, :index, :urn, attrs: %{}, children: []]
  end

  defmodule TextRun do
    @moduledoc """
    A run of character data within an element.
    """

    @type t :: %__MODULE__{
            index: non_neg_integer(),
            text: String.t(),
            tokens: [Kodon.Tokenizer.Token.t()]
          }

    defstruct [:index, :text, :tokens]
  end

  # Real-world Perseus-sourced TEI files commonly carry a slightly malformed
  # <?xml-model ...?> processing instruction (missing whitespace between
  # pseudo-attributes) that :xmerl_scan rejects outright. We don't use these
  # PIs for anything, so they're stripped rather than worked around.
  @xml_model_pi ~r/<\?xml-model\b.*?\?>/s

  @doc "Parse a TEI XML file into an xmerl DOM element."
  @spec parse(Path.t()) :: tuple()
  def parse(path) do
    path |> File.read!() |> parse_string()
  end

  @doc "Parse a TEI XML string into an xmerl DOM element."
  @spec parse_string(String.t()) :: tuple()
  def parse_string(xml) do
    cleaned = Regex.replace(@xml_model_pi, xml, "")

    # :xmerl_scan decodes its input per the XML prolog's own encoding
    # declaration, so it wants raw UTF-8 bytes here — not the already
    # code-point-decoded charlist String.to_charlist/1 would give, which
    # it would try to decode a second time and reject as illegal bytes.
    {doc, _rest} =
      :xmerl_scan.string(:binary.bin_to_list(cleaned), namespace_conformant: true)

    doc
  end

  @doc """
  Converts an xmerl subtree (typically an element or list of elements
  returned by `Kodon.CTSResolver.resolve/2`) into `%Element{}`/`%TextRun{}`
  structs, in document order.

  When `base_urn` is given, each element gets a `urn` of the form
  `base_urn <> "@<tagname>[n]"` (n = how many prior siblings share its
  tagname within this conversion), matching the addressable-element URN
  shape used elsewhere in Kodon.
  """
  @spec to_elements([tuple()] | tuple(), String.t() | nil) :: [Element.t()]
  def to_elements(xml_nodes, base_urn \\ nil)

  def to_elements(xml_nodes, base_urn) when is_list(xml_nodes) do
    {elements, _state} =
      Enum.map_reduce(xml_nodes, {0, %{}}, &convert(&1, base_urn, &2))

    Enum.reject(elements, &is_nil/1)
  end

  def to_elements(xml_node, base_urn), do: to_elements([xml_node], base_urn)

  @doc "Converts a single xmerl element into an `%Element{}`."
  @spec to_element(tuple(), String.t() | nil) :: Element.t()
  def to_element(xml_element, base_urn \\ nil) do
    [element] = to_elements([xml_element], base_urn)
    element
  end

  defp convert(
         xmlElement(name: name, attributes: attrs, content: content),
         base_urn,
         {index, counts}
       ) do
    tagname = to_string(name)
    n = Map.get(counts, tagname, 0)
    counts = Map.put(counts, tagname, n + 1)
    urn = if base_urn, do: "#{base_urn}@<#{tagname}>[#{n}]"

    {children, {index, counts}} =
      Enum.map_reduce(content, {index + 1, counts}, &convert(&1, base_urn, &2))

    element = %Element{
      tagname: tagname,
      attrs: attrs_map(attrs),
      children: Enum.reject(children, &is_nil/1),
      index: index,
      urn: urn
    }

    {element, {index, counts}}
  end

  defp convert(xmlText(value: value), _base_urn, {index, counts}) do
    text = IO.chardata_to_string(value)
    text_run = %TextRun{index: index, text: text, tokens: Tokenizer.tokenize(text)}
    {text_run, {index + 1, counts}}
  end

  # Comments, processing instructions, etc. — not renderable content.
  defp convert(_other, _base_urn, state), do: {nil, state}

  defp attrs_map(attrs) do
    Enum.into(attrs, %{}, fn a ->
      {to_string(xmlAttribute(a, :name)), IO.chardata_to_string(xmlAttribute(a, :value))}
    end)
  end

  # --- Text extraction (operates on already-converted %Element{}/%TextRun{} trees) ---

  @doc """
  Extract base text from an element, excluding `<note>` elements.
  """
  @spec base_text(Element.t() | TextRun.t()) :: String.t()
  def base_text(%Element{children: children}) do
    children
    |> Enum.reject(fn
      %Element{tagname: "note"} -> true
      _ -> false
    end)
    |> Enum.map(fn
      %TextRun{text: text} -> text
      %Element{} = el -> base_text(el)
    end)
    |> Enum.join()
  end

  def base_text(%TextRun{text: text}), do: text

  @doc """
  Extract all text from an element, including notes.
  """
  @spec full_text(Element.t() | TextRun.t()) :: String.t()
  def full_text(%Element{children: children}) do
    children
    |> Enum.map(fn
      %TextRun{text: text} -> Tokenizer.reconstruct(text)
      %Element{} = el -> full_text(el)
    end)
    |> Enum.join()
  end

  def full_text(%TextRun{text: text}), do: Tokenizer.reconstruct(text)

  @doc """
  Collapse whitespace in text: replace all whitespace sequences with a single
  space and trim leading/trailing whitespace.
  """
  @spec collapse_whitespace(String.t()) :: String.t()
  def collapse_whitespace(text) when is_binary(text) do
    text
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end
end
