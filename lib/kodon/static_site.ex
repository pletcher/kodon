defmodule Kodon.StaticSite do
  @moduledoc """
  Generates a static HTML build of a `Kodon.Site` and serves it locally for
  review.

  Rendering is done by calling the host app's Phoenix endpoint directly
  through Plug (the same mechanism `Phoenix.ConnTest` uses internally), so no
  running server is required — this is meant to be run from a Mix task in the
  host application, in an environment where its endpoint's code
  reloader/live-reload plugs are compiled out (see the module docs on your
  generated `Mix.Tasks.GenerateStatic` task).
  """

  require Logger

  alias Kodon.Texts

  @doc """
  Renders every route for `site` — its `extra_routes/0` plus one route per
  text across all of its `collections/0` — to `<output_dir>/<route>/index.html`,
  then copies `priv/static/assets` and `priv/static/images` into `output_dir`.

  Returns the output directory.
  """
  @spec generate(module(), keyword()) :: String.t()
  def generate(site, opts \\ []) do
    output_dir = Keyword.get(opts, :output_dir, default_output_dir())

    routes = site.extra_routes() ++ text_routes(site)
    Enum.each(routes, &generate_html_for_route(site, &1, output_dir))

    copy_dir("assets", output_dir)
    copy_dir("images", output_dir)

    output_dir
  end

  defp text_routes(site) do
    site
    |> Texts.collections()
    |> Enum.flat_map(fn collection ->
      Enum.map(collection.texts, fn text -> "/" <> text.urn end)
    end)
  end

  defp generate_html_for_route(site, route_path, output_dir) do
    endpoint = site.endpoint()

    conn =
      :get
      |> Plug.Test.conn(route_path)
      |> endpoint.call(endpoint.init([]))

    if conn.status != 200 do
      Logger.warning("#{route_path} responded with status #{conn.status}")
    end

    page_dir = Path.join(output_dir, route_path)
    File.mkdir_p!(page_dir)
    File.write!(Path.join(page_dir, "index.html"), conn.resp_body)
    Logger.info("generated #{route_path}")
  end

  defp copy_dir(name, output_dir) do
    src = Path.join([File.cwd!(), "priv", "static", name])
    dst = Path.join(output_dir, name)

    if File.exists?(src) do
      {:ok, files} = File.cp_r(src, dst)
      Logger.info("copied #{length(files)} file(s) to #{dst}")
    else
      Logger.warning(
        "nothing found at #{src} — run `mix assets.build` first if this is unexpected"
      )
    end
  end

  defp default_output_dir do
    app_name = Keyword.fetch!(Mix.Project.get().project(), :app)
    Path.join([:code.priv_dir(app_name) |> to_string(), "build"])
  end

  # --- Local dev server for the generated build ---

  @mime_types %{
    ".html" => "text/html; charset=utf-8",
    ".css" => "text/css; charset=utf-8",
    ".js" => "application/javascript",
    ".json" => "application/json",
    ".png" => "image/png",
    ".jpg" => "image/jpeg",
    ".jpeg" => "image/jpeg",
    ".gif" => "image/gif",
    ".svg" => "image/svg+xml",
    ".ico" => "image/x-icon",
    ".woff" => "font/woff",
    ".woff2" => "font/woff2"
  }

  @doc """
  Starts a blocking local dev server (raw `:gen_tcp`, no Bandit/Cowboy
  dependency) that serves the build directory produced by `generate/2`.

  Takes a `Kodon.Site` module for symmetry with `generate/2`, though it isn't
  otherwise used — everything served here already lives in `output_dir`.
  """
  @spec serve(module(), keyword()) :: no_return()
  def serve(_site, opts \\ []) do
    port = Keyword.get(opts, :port, 4001)

    output_dir =
      opts
      |> Keyword.get(:output_dir, default_output_dir())
      |> Path.expand()

    unless File.dir?(output_dir) do
      raise "Output directory #{output_dir} not found — run the static generate task first."
    end

    {:ok, socket} =
      :gen_tcp.listen(port, [:binary, packet: :http_bin, active: false, reuseaddr: true])

    Logger.info("Serving #{output_dir} at http://localhost:#{port}")

    accept_loop(socket, output_dir)
  end

  defp accept_loop(socket, output_dir) do
    {:ok, client} = :gen_tcp.accept(socket)
    Task.start(fn -> handle_connection(client, output_dir) end)
    accept_loop(socket, output_dir)
  end

  defp handle_connection(socket, output_dir) do
    case read_request(socket) do
      {:ok, path} ->
        serve_file(socket, output_dir, path)

      :error ->
        send_response(socket, 400, "text/plain", "Bad Request")
    end

    :gen_tcp.close(socket)
  end

  defp read_request(socket) do
    case :gen_tcp.recv(socket, 0, 5000) do
      {:ok, {:http_request, :GET, {:abs_path, path}, _}} ->
        drain_headers(socket)
        {:ok, URI.decode(to_string(path))}

      {:ok, {:http_request, _method, {:abs_path, path}, _}} ->
        drain_headers(socket)
        {:ok, URI.decode(to_string(path))}

      _ ->
        :error
    end
  end

  defp drain_headers(socket) do
    case :gen_tcp.recv(socket, 0, 5000) do
      {:ok, :http_eoh} -> :ok
      {:ok, {:http_header, _, _, _, _}} -> drain_headers(socket)
      _ -> :ok
    end
  end

  defp serve_file(socket, output_dir, path) do
    path = path |> String.split("?") |> hd()

    file_path =
      cond do
        path == "/" ->
          Path.join(output_dir, "index.html")

        String.ends_with?(path, "/") ->
          Path.join(output_dir, path <> "index.html")

        true ->
          full = Path.join(output_dir, path)

          if File.dir?(full) do
            Path.join(full, "index.html")
          else
            full
          end
      end

    file_path = Path.expand(file_path)

    unless file_path == output_dir or String.starts_with?(file_path, output_dir <> "/") do
      send_response(socket, 403, "text/plain", "Forbidden")
    else
      case File.read(file_path) do
        {:ok, content} ->
          ext = Path.extname(file_path)
          content_type = Map.get(@mime_types, ext, "application/octet-stream")
          log_request(200, path)
          send_response(socket, 200, content_type, content)

        {:error, _} ->
          log_request(404, path)
          send_response(socket, 404, "text/html; charset=utf-8", not_found_html(path))
      end
    end
  end

  defp send_response(socket, status, content_type, body) do
    status_text =
      case status do
        200 -> "OK"
        400 -> "Bad Request"
        403 -> "Forbidden"
        404 -> "Not Found"
      end

    response = [
      "HTTP/1.1 #{status} #{status_text}\r\n",
      "Content-Type: #{content_type}\r\n",
      "Content-Length: #{byte_size(body)}\r\n",
      "Connection: close\r\n",
      "\r\n",
      body
    ]

    :gen_tcp.send(socket, response)
  end

  defp log_request(status, path) do
    Logger.info("#{status} #{path}")
  end

  defp not_found_html(path) do
    """
    <!DOCTYPE html>
    <html><head><title>404 Not Found</title></head>
    <body><h1>404 Not Found</h1><p>#{path}</p>
    <p><a href="/">Back to home</a></p></body></html>
    """
  end
end
