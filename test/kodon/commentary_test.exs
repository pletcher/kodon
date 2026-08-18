defmodule Kodon.CommentaryTest do
  use ExUnit.Case, async: true

  alias Kodon.Commentary

  describe "get_comments_for_text/2" do
    test "returns comments for the requested text, sorted by citation" do
      comments = Commentary.get_comments_for_text(Kodon.TestSite, "tlg0033.tlg001.test-grc1:1")

      assert [%{author: "A. Scholar", body: "A comment about text 1."}] = comments
    end

    test "picks up :contributors: as extra authors via the raw metadata" do
      [comment] = Commentary.get_comments_for_text(Kodon.TestSite, "tlg0033.tlg001.test-grc1:2")

      assert comment.body == "A comment about text 2, with **bold** text."
    end

    test "returns [] for a text with no comments" do
      assert Commentary.get_comments_for_text(Kodon.TestSite, "tlg0033.tlg001.test-grc1:99") ==
               []
    end

    test "returns [] for a malformed URN" do
      assert Commentary.get_comments_for_text(Kodon.TestSite, "not a urn") == []
    end
  end

  describe "render_body/1" do
    test "renders markdown to HTML" do
      assert Commentary.render_body("**bold**") == "<p><strong>bold</strong></p>"
    end
  end

  describe "citation_from_urn/1" do
    test "formats a range citation with an en dash" do
      assert Commentary.citation_from_urn("urn:cts:greekLit:tlg0033.tlg001:5.1-5.8") == "5.1–5.8"
    end

    test "strips a trailing @token reference" do
      assert Commentary.citation_from_urn(
               "urn:cts:greekLit:tlg0033.tlg001.perseus-grc2:5.2@token"
             ) ==
               "5.2"
    end
  end
end
