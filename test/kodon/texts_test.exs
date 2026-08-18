defmodule Kodon.TextsTest do
  use ExUnit.Case, async: true

  alias Kodon.Texts

  describe "collections/1" do
    test "lists the works declared by site.collections/0, with their texts" do
      [collection] = Texts.collections(Kodon.TestSite)

      assert collection.title == "Test Odes"
      assert collection.urn == "urn:cts:greekLit:tlg0033.tlg001.test-grc1"
      assert Enum.map(collection.texts, & &1.n) == ["1", "2"]
    end

    test "skips (and logs) collections it can't find" do
      assert Texts.collections(Kodon.TestSite.MissingCollection) == []
    end
  end

  describe "get_text/2" do
    test "returns the requested text's textpart and elements" do
      assert {:ok, text} = Texts.get_text(Kodon.TestSite, "tlg0033.tlg001.test-grc1:1")

      assert text.title == "Test Odes"
      assert text.urn == "urn:cts:greekLit:tlg0033.tlg001.test-grc1:1"
      assert text.textpart.n == "1"
      # get_text renders exactly what citeStructure resolved — here, the
      # whole matched <div type="textpart"> (poem 1's own container), not
      # its lines flattened out.
      assert [%{tagname: "div"} = poem] = text.elements
      lines = Enum.filter(poem.children, &match?(%Kodon.TEIParser.Element{}, &1))
      assert Enum.map(lines, & &1.tagname) == ["l", "l"]
    end

    test "returns :error for an unknown text number" do
      assert Texts.get_text(Kodon.TestSite, "tlg0033.tlg001.test-grc1:99") == :error
    end

    test "returns :error for a malformed URN" do
      assert Texts.get_text(Kodon.TestSite, "not a urn") == :error
    end
  end
end
