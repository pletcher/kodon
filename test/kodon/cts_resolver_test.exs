defmodule Kodon.CTSResolverTest do
  use ExUnit.Case, async: true

  alias Kodon.CTSResolver
  alias Kodon.TEIParser

  @fixtures_dir Path.join(__DIR__, "../fixtures")

  defp fixture(name), do: TEIParser.parse(Path.join(@fixtures_dir, name))

  defp tagnames(elements), do: Enum.map(elements, &TEIParser.to_element(&1).tagname)
  defp element_attr(element, name), do: TEIParser.to_element(element).attrs[name]

  describe "single-level citeStructure (Pindar-shaped: poem)" do
    setup do: %{dom: fixture("tei_pindar_shaped.xml")}

    test "resolves an exact match", %{dom: dom} do
      assert {:ok, "poem", [el]} = CTSResolver.resolve(dom, "1")
      assert element_attr(el, "n") == "1"
    end

    test "returns :error for an unknown number", %{dom: dom} do
      assert CTSResolver.resolve(dom, "99") == :error
    end

    test "toc/1 lists both poems with correct urns and labels", %{dom: dom} do
      base = CTSResolver.base_urn(dom)
      assert base == "urn:cts:greekLit:tlg0033.tlg001.test"

      assert [poem1, poem2] = CTSResolver.toc(dom)
      assert poem1.label == "Poem 1"
      assert poem1.urn == base <> ":1"
      assert poem1.subpassages == []

      assert poem2.label == "Poem 2"
      assert poem2.urn == base <> ":2"
    end
  end

  describe "two-level citeStructure (book/section)" do
    setup do: %{dom: fixture("tei_prose_shaped.xml")}

    test "resolves a compound exact match", %{dom: dom} do
      assert {:ok, "section", [el]} = CTSResolver.resolve(dom, "1.2")
      assert element_attr(el, "n") == "2"
    end

    test "resolves the shallower (book) level alone", %{dom: dom} do
      assert {:ok, "book", [el]} = CTSResolver.resolve(dom, "2")
      assert element_attr(el, "n") == "2"
    end

    test "toc/1 nests sections under their book, with correct urns", %{dom: dom} do
      base = CTSResolver.base_urn(dom)
      assert [book1, book2] = CTSResolver.toc(dom)

      assert book1.label == "Book 1"
      assert book1.urn == base <> ":1"
      assert Enum.map(book1.subpassages, & &1.label) == ["Section 1", "Section 2"]
      assert Enum.map(book1.subpassages, & &1.urn) == [base <> ":1.1", base <> ":1.2"]

      assert book2.label == "Book 2"
      assert Enum.map(book2.subpassages, & &1.urn) == [base <> ":2.1"]
    end
  end

  describe "flat line-level citeStructure (drama-shaped: no div wrapper)" do
    setup do: %{dom: fixture("tei_drama_shaped.xml")}

    test "resolves a single exact line", %{dom: dom} do
      assert {:ok, "line", [el]} = CTSResolver.resolve(dom, "3")
      assert element_attr(el, "n") == "3"
    end

    test "resolves a range, including interstitial non-<l> elements like <stage>", %{dom: dom} do
      assert {:ok, "line", elements} = CTSResolver.resolve(dom, "2-4")
      assert tagnames(elements) == ["l", "l", "stage", "l"]
      assert [_, _, _, last] = elements
      assert element_attr(last, "n") == "4"
    end

    test "a single-line \"range\" (start == end) resolves to just that element", %{dom: dom} do
      assert {:ok, "line", [el]} = CTSResolver.resolve(dom, "3-3")
      assert element_attr(el, "n") == "3"
    end

    test "returns :error when the range's endpoints don't both resolve", %{dom: dom} do
      assert CTSResolver.resolve(dom, "2-99") == :error
    end

    test "returns :error when the range is backwards", %{dom: dom} do
      assert CTSResolver.resolve(dom, "4-2") == :error
    end

    test "toc/1 lists every line", %{dom: dom} do
      assert CTSResolver.toc(dom) |> Enum.map(& &1.n) == ["1", "2", "3", "4", "5"]
    end
  end

  describe "scene-level citeStructure with a computed range use= (real drama shape: body[@xml:base], <sp>-wrapped lines)" do
    setup do: %{dom: fixture("tei_drama_scene_shaped.xml")}

    test "base_urn/1 resolves from body[@xml:base], with no edition/translation div at all", %{
      dom: dom
    } do
      assert CTSResolver.base_urn(dom) == "urn:cts:greekLit:tlg9999.tlg999.test"
    end

    test "toc/1 computes each scene's range from its first/last line via (expr)[N]/@attr in use=",
         %{dom: dom} do
      base = CTSResolver.base_urn(dom)

      assert [scene1, scene2] = CTSResolver.toc(dom)
      assert scene1.n == "1-3"
      assert scene1.urn == base <> ":1-3"
      # A one-line scene still computes "4-4" (first == last) — the use=
      # expression doesn't special-case a single line.
      assert scene2.n == "4-4"
      assert scene2.urn == base <> ":4-4"
    end

    test "resolve/2 matches a scene by its exact computed range", %{dom: dom} do
      assert {:ok, "scene", [el]} = CTSResolver.resolve(dom, "1-3")
      assert TEIParser.to_element(el).tagname == "div"
    end
  end

  describe "no citeStructure declared" do
    test "cite_levels/1 returns [], resolve/2 and toc/1 fail closed" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>T</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc></teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg9999.tlg001.test" xml:lang="grc">
            <p>plain text, no structural divisions</p>
          </div>
        </body></text>
      </TEI>
      """

      dom = TEIParser.parse_string(xml)
      assert CTSResolver.cite_levels(dom) == []
      assert CTSResolver.resolve(dom, "1") == :error
      assert CTSResolver.toc(dom) == []
    end
  end
end
