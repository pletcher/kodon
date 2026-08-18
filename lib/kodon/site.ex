defmodule Kodon.Site do
  @moduledoc """
  Behaviour a host Phoenix application implements to tell Kodon where its
  content lives and how its endpoint/router are wired up.

  ## Example

      defmodule MyAppWeb.Site do
        @behaviour Kodon.Site

        @impl true
        def tei_dir, do: Application.app_dir(:my_app, "priv/static/tei/data")

        @impl true
        def commentary_dir, do: Application.app_dir(:my_app, "priv/static/commentary")

        @impl true
        def collections, do: ["tlg0033.tlg001", "tlg0033.tlg002"]

        @impl true
        def endpoint, do: MyAppWeb.Endpoint

        @impl true
        def router, do: MyAppWeb.Router

        @impl true
        def extra_routes, do: ["/", "/about"]
      end
  """

  @doc "Directory containing TEI XML files, one work per file, organized as `<work_id>/<version>.xml`."
  @callback tei_dir() :: String.t()

  @doc "Directory containing commentary markdown files."
  @callback commentary_dir() :: String.t()

  @doc "Work ids (e.g. `\"tlg0033.tlg001\"`) to expose as collections, in display order."
  @callback collections() :: [String.t()]

  @doc "The host application's Phoenix endpoint module."
  @callback endpoint() :: module()

  @doc "The host application's Phoenix router module."
  @callback router() :: module()

  @doc "Routes beyond the generated ode/passage routes to include in a static build, e.g. `[\"/\", \"/about\"]`."
  @callback extra_routes() :: [String.t()]
end
