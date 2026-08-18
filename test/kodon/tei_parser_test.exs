defmodule Kodon.TEIParserTest do
  use ExUnit.Case, async: true

  alias Kodon.TEIParser
  alias Kodon.TEIParser.Textpart

  @fixtures_dir Path.join(__DIR__, "../fixtures")

  describe "citeStructure-driven parsing" do
    test "a single-level (poem) citeStructure, as used by Pindar-shaped TEI" do
      parsed = TEIParser.parse(Path.join(@fixtures_dir, "tei_pindar_shaped.xml"))

      assert parsed.urn == "urn:cts:greekLit:tlg0033.tlg001.test"

      assert [%Textpart{} = edition, poem1, poem2] = parsed.textparts
      assert edition.depth == 0
      assert edition.urn == parsed.urn

      assert poem1.depth == 1
      assert poem1.subtype == "poem"
      assert poem1.n == "1"
      assert poem1.urn == "#{parsed.urn}:1"

      assert poem2.depth == 1
      assert poem2.n == "2"
      assert poem2.urn == "#{parsed.urn}:2"

      toc = TEIParser.create_table_of_contents(parsed.textparts)
      assert Enum.map(toc, & &1.label) == ["Poem 1", "Poem 2"]
    end

    test "a two-level (book/section) citeStructure, as used by prose TEI" do
      parsed = TEIParser.parse(Path.join(@fixtures_dir, "tei_prose_shaped.xml"))

      assert parsed.urn == "urn:cts:greekLit:tlg0057.tlg010.test"

      by_citation = Map.new(parsed.textparts, &{&1.n && {&1.depth, &1.location}, &1})

      book1 = by_citation[{1, ["1"]}]
      assert book1.urn == "#{parsed.urn}:1"
      assert book1.subtype == "book"

      section_1_1 = by_citation[{2, ["1", "1"]}]
      assert section_1_1.urn == "#{parsed.urn}:1.1"
      assert section_1_1.subtype == "section"

      section_1_2 = by_citation[{2, ["1", "2"]}]
      assert section_1_2.urn == "#{parsed.urn}:1.2"

      book2 = by_citation[{1, ["2"]}]
      assert book2.urn == "#{parsed.urn}:2"

      section_2_1 = by_citation[{2, ["2", "1"]}]
      assert section_2_1.urn == "#{parsed.urn}:2.1"

      toc = TEIParser.create_table_of_contents(parsed.textparts)
      assert [%{label: "Book 1", subpassages: sub1}, %{label: "Book 2"}] = toc
      assert Enum.map(sub1, & &1.label) == ["Section 1", "Section 2"]
    end

    test "a document with no citeStructure still parses, with only the edition wrapper" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>No Structure</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc></teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg9999.tlg001.test" xml:lang="grc">
            <p>plain text, no structural divisions</p>
          </div>
        </body></text>
      </TEI>
      """

      parsed = TEIParser.parse_string(xml)

      assert [%Textpart{depth: 0}] = parsed.textparts
      assert TEIParser.create_table_of_contents(parsed.textparts) == []
    end
  end

  describe "text extraction" do
    test "base_text/1 excludes notes, full_text/1 includes them" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>T</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc>
          <encodingDesc>
            <refsDecl n="CTS" xml:id="CTS">
              <citeStructure match="/TEI/text/body" use="@xml:base">
                <citeStructure unit="poem" match="div[@type='textpart']" use="@n"/>
              </citeStructure>
            </refsDecl>
          </encodingDesc>
        </teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg0001.tlg001.test" xml:lang="grc">
            <div type="textpart" subtype="poem" n="1">
              <p>The anger <note>a gloss</note> of Achilles</p>
            </div>
          </div>
        </body></text>
      </TEI>
      """

      parsed = TEIParser.parse_string(xml)
      [p] = Enum.filter(parsed.elements, &(&1.tagname == "p"))

      assert TEIParser.base_text(p) == "The anger  of Achilles"
      assert TEIParser.full_text(p) == "The anger a gloss of Achilles"
    end
  end
end
