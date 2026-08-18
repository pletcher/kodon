defmodule Kodon.Components.ThreeColumnLayout do
  @moduledoc """
  The nav / text / commentary three-column layout shared by passage pages,
  plus small components for rendering nav entries and commentary cards inside
  it.
  """

  use Phoenix.Component

  slot :nav, required: true
  slot :text, required: true
  slot :commentary

  def three_column(assigns) do
    ~H"""
    <div class="flex gap-6 px-4 py-10 sm:px-6 sm:py-16 lg:px-8">
      <nav class="w-52 shrink-0 sticky top-4 self-start max-h-[calc(100vh-2rem)] overflow-y-auto">
        <ul class="menu menu-sm bg-base-100 rounded-box w-full">
          {render_slot(@nav)}
        </ul>
      </nav>

      <article class="tei-text flex-1 min-w-0">
        {render_slot(@text)}
      </article>

      <%= if @commentary != [] do %>
        <aside class="w-80 shrink-0 flex flex-col gap-3">
          {render_slot(@commentary)}
        </aside>
      <% end %>
    </div>
    """
  end

  attr :collection, :map, required: true, doc: "a %{title:, urn:, texts:} collection"
  attr :current_urn, :string, required: true

  def nav_collection(assigns) do
    ~H"""
    <li>
      <details open={String.starts_with?(@current_urn, @collection.urn)}>
        <summary class="font-semibold">{@collection.title}</summary>
        <ul>
          <%= for text <- @collection.texts do %>
            <.nav_text text={text} collection_title={@collection.title} current_urn={@current_urn} />
          <% end %>
        </ul>
      </details>
    </li>
    """
  end

  attr :text, :map, required: true, doc: "a %{urn:, n:, unit:} table-of-contents entry"
  attr :collection_title, :string, required: true
  attr :current_urn, :string, required: true

  def nav_text(assigns) do
    ~H"""
    <li>
      <a
        href={"/" <> @text.urn}
        class={if @text.urn == @current_urn, do: "menu-active", else: ""}
      >
        {@collection_title} {@text.n}
      </a>
    </li>
    """
  end

  attr :comment, :map, required: true, doc: "a comment map from Kodon.Commentary"

  def commentary_card(assigns) do
    ~H"""
    <details class="group rounded-box border border-base-300 bg-base-100 text-sm">
      <summary class="flex cursor-pointer list-none items-center justify-between px-4 py-3 gap-3">
        <span class="font-medium truncate">{@comment.author}</span>
        <code class="text-xs text-base-content/60 shrink-0">
          {Kodon.Commentary.citation_from_urn(@comment.urn)}
        </code>
      </summary>
      <div class="px-4 pb-4 pt-1 prose prose-sm max-w-none">
        {Phoenix.HTML.raw(Kodon.Commentary.render_body(@comment.body))}
      </div>
    </details>
    """
  end
end
