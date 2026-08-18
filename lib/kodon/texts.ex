defmodule Kodon.Texts do
  @moduledoc """
  Loads TEI-encoded texts for a `Kodon.Site`, exposing them as collections
  (works) and individual citable texts — whatever the document's own
  `citeStructure` names as its top citable unit (a poem, a book, a chapter,
  etc.), resolved via `Kodon.CTSResolver`.

  Expects `site.tei_dir()` to contain one directory per author, each holding
  one directory per work, each holding one or more `<work_version>.xml` TEI
  files — the same `data/<author>/<work>/<author>.<work>.<version>.xml` layout
  used by Perseus's `canonical-greekLit` corpus.
  """

  require Logger

  alias Kodon.CTSResolver
  alias Kodon.TEIParser

  # Guards against path traversal: partial_urn ends up embedded in a
  # Path.join/File.ls call below, so reject anything but the characters a
  # real CTS URN segment can contain (no "/", "..", or encoded separators).
  @valid_urn ~r/^[\w.:@-]+$/

  @doc """
  Lists all collections (works) declared by `site.collections/0`, each as
  `%{title:, urn:, texts:}`, where `texts` are the top-level citable
  passages (`Kodon.CTSResolver.toc/1`'s top level) in document order.
  """
  def collections(site) do
    site.collections()
    |> Enum.map(&load_collection(site, &1))
    |> Enum.reject(&is_nil/1)
  end

  @doc """
  Accepts a partial URN like "tlg0033.tlg001.perseus-grc2:1" (or a range,
  e.g. "...:280-283"). Returns `{:ok, text_data}` or `:error`.
  """
  def get_text(site, partial_urn) do
    with true <- Regex.match?(@valid_urn, partial_urn),
         [work_version, passage] <- String.split(partial_urn, ":", parts: 2),
         [_author, _work_id, _version] <- String.split(work_version, "."),
         path when not is_nil(path) <- tei_path_for(site, work_version),
         dom <- parse_cached(path),
         {:ok, unit, xml_elements} <- CTSResolver.resolve(dom, passage) do
      base = CTSResolver.base_urn(dom)
      urn = base <> ":" <> passage
      elements = TEIParser.to_elements(xml_elements, urn)
      textpart = %{urn: urn, n: passage, unit: unit}

      {:ok, %{title: work_title(dom), urn: urn, textpart: textpart, elements: elements}}
    else
      _ -> :error
    end
  end

  defp load_collection(site, collection_id) do
    with [author, work_id] <- String.split(collection_id, ".", parts: 2),
         path when not is_nil(path) <- find_grc_file(site, author, work_id),
         dom <- parse_cached(path) do
      texts = dom |> CTSResolver.toc() |> Enum.map(&Map.drop(&1, [:subpassages]))
      %{title: work_title(dom), urn: CTSResolver.base_urn(dom), texts: texts}
    else
      error ->
        Logger.warning("Failed to load collection #{collection_id}: #{inspect(error)}")
        nil
    end
  end

  defp find_grc_file(site, author, work_id) do
    dir = Path.join([site.tei_dir(), author, work_id])

    case File.ls(dir) do
      {:ok, files} ->
        files
        |> Enum.filter(&String.ends_with?(&1, ".xml"))
        |> Enum.find(&String.contains?(&1, "grc"))
        |> then(&if(&1, do: Path.join(dir, &1)))

      _ ->
        nil
    end
  end

  defp tei_path_for(site, work_version) do
    case String.split(work_version, ".") do
      [author, work_id, _version] ->
        dir = Path.join([site.tei_dir(), author, work_id])
        candidate = Path.join(dir, "#{work_version}.xml")

        if File.exists?(candidate) do
          candidate
        else
          case File.ls(dir) do
            {:ok, files} ->
              files
              |> Enum.find(&(Path.basename(&1, ".xml") == work_version))
              |> then(&if(&1, do: Path.join(dir, &1)))

            _ ->
              nil
          end
        end

      _ ->
        nil
    end
  end

  # Cheap in-process memoization so a static-site build (which requests every
  # text in a work individually) only parses each TEI file once.
  defp parse_cached(path) do
    key = {__MODULE__, :parsed, path}

    case :persistent_term.get(key, :not_cached) do
      :not_cached ->
        parsed = TEIParser.parse(path)
        :persistent_term.put(key, parsed)
        parsed

      parsed ->
        parsed
    end
  end

  defp work_title(dom) do
    case CTSResolver.title_element(dom) do
      nil ->
        nil

      head ->
        head |> TEIParser.to_element() |> TEIParser.base_text() |> TEIParser.collapse_whitespace()
    end
  end
end
