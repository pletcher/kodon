defmodule Kodon.TextsTest do
  use ExUnit.Case, async: true

  alias Kodon.Texts

  describe "collections/1" do
    test "lists the works declared by site.collections/0, with their poems" do
      [collection] = Texts.collections(Kodon.TestSite)

      assert collection.title == "Test Odes"
      assert collection.urn == "urn:cts:greekLit:tlg0033.tlg001.test-grc1"
      assert Enum.map(collection.poems, & &1.n) == ["1", "2"]
    end

    test "skips (and logs) collections it can't find" do
      assert Texts.collections(Kodon.TestSite.MissingCollection) == []
    end
  end

  describe "get_poem/2" do
    test "returns the requested poem's textpart and elements" do
      assert {:ok, poem} = Texts.get_poem(Kodon.TestSite, "tlg0033.tlg001.test-grc1:1")

      assert poem.title == "Test Odes"
      assert poem.urn == "urn:cts:greekLit:tlg0033.tlg001.test-grc1:1"
      assert poem.textpart.n == "1"
      assert Enum.map(poem.elements, & &1.tagname) == ["l", "l"]
    end

    test "returns :error for an unknown poem number" do
      assert Texts.get_poem(Kodon.TestSite, "tlg0033.tlg001.test-grc1:99") == :error
    end

    test "returns :error for a malformed URN" do
      assert Texts.get_poem(Kodon.TestSite, "not a urn") == :error
    end
  end
end
