defmodule Harbor.Web.Admin.ProductLive.Index do
  @moduledoc """
  Admin LiveView for listing and managing products.
  """
  use Harbor.Web, :live_view

  alias Harbor.Catalog

  @impl true
  def render(assigns) do
    ~H"""
    <AdminLayouts.app
      flash={@flash}
      current_scope={@current_scope}
      page_title={@page_title}
      current_path={@current_path}
      socket={@socket}
    >
      <div :if={@pagination.total > 0} id="products-header" class="scroll-mt-20">
        <.header>
          Listing Products
          <:actions>
            <.button variant="primary" navigate={admin_path(@socket, "/products/new")}>
              <.icon name="hero-plus" /> New Product
            </.button>
          </:actions>
        </.header>
      </div>

      <div :if={@pagination.total == 0} class="mt-8">
        <.empty_state
          icon="hero-shopping-bag"
          action_label="New Product"
          navigate={admin_path(@socket, "/products/new")}
        >
          <:header>No products</:header>
          <:subheader>Add your first product to start building your catalog.</:subheader>
        </.empty_state>
      </div>

      <.table
        :if={@pagination.total > 0}
        id="products"
        rows={@streams.products}
        row_click={
          fn {_id, product} -> JS.navigate(admin_path(@socket, "/products/#{product.id}")) end
        }
      >
        <:col :let={{_id, product}} label="Name">{product.name}</:col>
        <:col :let={{_id, product}} label="Description">{product.description}</:col>
        <:col :let={{_id, product}} label="Status">{product.status}</:col>
        <:action :let={{_id, product}}>
          <div class="sr-only">
            <.link navigate={admin_path(@socket, "/products/#{product.id}")}>Show</.link>
          </div>
          <.link
            navigate={admin_path(@socket, "/products/#{product.id}/edit")}
            class="text-indigo-600 transition hover:text-indigo-500 dark:text-indigo-400 dark:hover:text-indigo-300"
          >
            Edit
          </.link>
        </:action>
        <:action :let={{id, product}}>
          <.link
            phx-click={JS.push("delete", value: %{id: product.id}) |> hide("##{id}")}
            data-confirm="Are you sure?"
            class="text-red-600 transition hover:text-red-500 dark:text-red-400 dark:hover:text-red-300"
          >
            Delete
          </.link>
        </:action>
      </.table>

      <.pagination
        id="products-pagination"
        page={@pagination.page}
        total_pages={@pagination.total_pages}
        page_path={&products_path(@socket, @params, &1)}
      />
    </AdminLayouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Listing Products")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, load_products(socket, params)}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    product = Catalog.get_product!(id)
    {:ok, _} = Catalog.delete_product(product)

    %{params: params, pagination: pagination} = socket.assigns

    if last_page_disappears?(pagination) do
      path = products_path(socket, params, pagination.page - 1)
      {:noreply, push_patch(socket, to: path, replace: true)}
    else
      {:noreply, load_products(socket, params)}
    end
  end

  defp load_products(socket, params) do
    result = Catalog.list_products(socket.assigns.current_scope, params)
    {products, pagination} = Map.pop!(result, :entries)

    socket
    |> assign(params: params, pagination: pagination)
    |> stream(:products, products, reset: true)
  end

  defp last_page_disappears?(%{page: page, per_page: per_page, total: total}) do
    page > 1 and total - 1 == (page - 1) * per_page
  end

  defp products_path(socket, params, page) do
    params = if page == 1, do: Map.delete(params, "page"), else: Map.put(params, "page", page)
    query = if map_size(params) > 0, do: Plug.Conn.Query.encode(params)

    URI.to_string(%URI{
      path: admin_path(socket, "/products"),
      query: query,
      fragment: "products-header"
    })
  end
end
