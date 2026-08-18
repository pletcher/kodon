defmodule Kodon.TEIParserTest do
  use ExUnit.Case, async: true

  alias Kodon.TEIParser

  @fixtures_dir Path.join(__DIR__, "../fixtures")

  # TEIParser is citeStructure-agnostic (that's Kodon.CTSResolver's job), so
  # these tests grab an element to convert via plain XPath rather than going
  # through resolve/2.
  defp xpath_one(dom, expr) do
    [first | _] = :xmerl_xpath.string(String.to_charlist(expr), dom)
    first
  end

  describe "parse/1 and parse_string/1" do
    test "parses a well-formed TEI file into an xmerl DOM" do
      dom = TEIParser.parse(Path.join(@fixtures_dir, "tei_pindar_shaped.xml"))
      assert Kodon.CTSResolver.base_urn(dom) == "urn:cts:greekLit:tlg0033.tlg001.test"
    end

    test "strips a malformed <?xml-model ...?> PI that :xmerl_scan would otherwise reject" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <?xml-model href="https://epidoc.stoa.org/schema/latest/tei-epidoc.rng"schematypens="http://relaxng.org/ns/structure/1.0"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>T</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc></teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg9999.tlg001.test" xml:lang="grc">
            <p>hello</p>
          </div>
        </body></text>
      </TEI>
      """

      dom = TEIParser.parse_string(xml)
      assert Kodon.CTSResolver.base_urn(dom) == "urn:cts:greekLit:tlg9999.tlg001.test"
    end
  end

  describe "to_element/2 and to_elements/2" do
    test "converts an xmerl subtree into %Element{}/%TextRun{} structs, assigning urns from base_urn" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>T</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc></teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg0001.tlg001.test" xml:lang="grc">
            <p>hello <b>world</b></p>
          </div>
        </body></text>
      </TEI>
      """

      dom = TEIParser.parse_string(xml)
      p_element = xpath_one(dom, "//*[local-name()='body']//*[local-name()='p']")

      p = TEIParser.to_element(p_element, "urn:cts:greekLit:tlg0001.tlg001.test")

      assert p.tagname == "p"
      assert p.urn == "urn:cts:greekLit:tlg0001.tlg001.test@<p>[0]"
      assert [%TEIParser.TextRun{text: "hello "}, %TEIParser.Element{tagname: "b"}] = p.children
    end
  end

  describe "text extraction" do
    test "base_text/1 excludes notes, full_text/1 includes them" do
      xml = """
      <?xml version="1.0" encoding="UTF-8"?>
      <TEI xmlns="http://www.tei-c.org/ns/1.0">
        <teiHeader><fileDesc><titleStmt><title>T</title></titleStmt>
          <publicationStmt><p>Test</p></publicationStmt>
          <sourceDesc><p>Test</p></sourceDesc></fileDesc></teiHeader>
        <text><body>
          <div type="edition" n="urn:cts:greekLit:tlg0001.tlg001.test" xml:lang="grc">
            <p>The anger <note>a gloss</note> of Achilles</p>
          </div>
        </body></text>
      </TEI>
      """

      dom = TEIParser.parse_string(xml)
      p_element = xpath_one(dom, "//*[local-name()='body']//*[local-name()='p']")
      p = TEIParser.to_element(p_element)

      assert TEIParser.base_text(p) == "The anger  of Achilles"
      assert TEIParser.full_text(p) == "The anger a gloss of Achilles"
    end
  end
end
