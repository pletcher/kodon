defmodule Kodon.TestSite do
  @moduledoc """
  A `Kodon.Site` implementation pointing at `test/fixtures/site`, used by
  `Kodon.TextsTest` and `Kodon.CommentaryTest`. `endpoint/0` and `router/0`
  aren't exercised by those tests, so they return placeholder atoms.
  """

  @behaviour Kodon.Site

  @fixtures_dir Path.expand("../fixtures/site", __DIR__)

  @impl true
  def tei_dir, do: Path.join(@fixtures_dir, "tei")

  @impl true
  def commentary_dir, do: Path.join(@fixtures_dir, "commentary")

  @impl true
  def collections, do: ["tlg0033.tlg001"]

  @impl true
  def endpoint, do: __MODULE__.NoEndpoint

  @impl true
  def router, do: __MODULE__.NoRouter

  @impl true
  def extra_routes, do: ["/"]

  defmodule MissingCollection do
    @moduledoc "A `Kodon.Site` whose `collections/0` names a work that doesn't exist."

    @behaviour Kodon.Site

    @impl true
    def tei_dir, do: Kodon.TestSite.tei_dir()
    @impl true
    def commentary_dir, do: Kodon.TestSite.commentary_dir()
    @impl true
    def collections, do: ["tlg9999.tlg001"]
    @impl true
    def endpoint, do: nil
    @impl true
    def router, do: nil
    @impl true
    def extra_routes, do: []
  end
end
