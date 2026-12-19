defmodule Harbor.Web.Admin.CustomerLive.Index do
  use Harbor.Web, :live_view

  alias Harbor.Customers
  alias Harbor.Web.PaginationHelpers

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
      <div :if={@pagination.total > 0} id="customers-header" class="scroll-mt-20">
        <.header>
          Listing Customers
          <:actions>
            <.button variant="primary" navigate={admin_path(@socket, "/customers/new")}>
              <.icon name="hero-plus" /> New Customer
            </.button>
          </:actions>
        </.header>
      </div>

      <div :if={@pagination.total == 0} class="mt-8">
        <.empty_state
          icon="hero-user-group"
          action_label="New Customer"
          navigate={admin_path(@socket, "/customers/new")}
        >
          <:header>No customers</:header>
          <:subheader>Get started by creating your first customer.</:subheader>
        </.empty_state>
      </div>

      <.table
        :if={@pagination.total > 0}
        id="customers"
        rows={@streams.customers}
        row_click={
          fn {_id, customer} -> JS.navigate(admin_path(@socket, "/customers/#{customer.id}")) end
        }
      >
        <:col :let={{_id, customer}} label="First name">{customer.first_name}</:col>
        <:col :let={{_id, customer}} label="Last name">{customer.last_name}</:col>
        <:col :let={{_id, customer}} label="Company name">{customer.company_name}</:col>
        <:col :let={{_id, customer}} label="Email">{customer.email}</:col>
        <:col :let={{_id, customer}} label="Phone">{customer.phone}</:col>
        <:col :let={{_id, customer}} label="Status">{customer.status}</:col>
        <:action :let={{_id, customer}}>
          <div class="sr-only">
            <.link navigate={admin_path(@socket, "/customers/#{customer.id}")}>Show</.link>
          </div>
          <.link
            navigate={admin_path(@socket, "/customers/#{customer.id}/edit")}
            class="text-indigo-600 transition hover:text-indigo-500 dark:text-indigo-400 dark:hover:text-indigo-300"
          >
            Edit
          </.link>
        </:action>
        <:action :let={{id, customer}}>
          <.link
            phx-click={JS.push("delete", value: %{id: customer.id}) |> hide("##{id}")}
            data-confirm="Are you sure?"
            class="text-red-600 transition hover:text-red-500 dark:text-red-400 dark:hover:text-red-300"
          >
            Delete
          </.link>
        </:action>
      </.table>

      <.pagination
        id="customers-pagination"
        page={@pagination.page}
        total_pages={@pagination.total_pages}
        page_path={&customers_path(@socket, @params, &1)}
      />
    </AdminLayouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, :page_title, "Listing Customers")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply, load_customers(socket, params)}
  end

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    %{current_scope: scope, params: params, pagination: pagination} = socket.assigns
    customer = Customers.get_customer!(scope, id)
    {:ok, _} = Customers.delete_customer(scope, customer)

    if PaginationHelpers.last_page_disappears?(pagination) do
      path = customers_path(socket, params, pagination.page - 1)
      {:noreply, push_patch(socket, to: path, replace: true)}
    else
      {:noreply, load_customers(socket, params)}
    end
  end

  defp load_customers(socket, params) do
    result = Customers.list_customers(socket.assigns.current_scope, params)
    {customers, pagination} = Map.pop!(result, :entries)

    socket
    |> assign(params: params, pagination: pagination)
    |> stream(:customers, customers, reset: true)
  end

  defp customers_path(socket, params, page) do
    admin_path(socket, "/customers", PaginationHelpers.put_page(params, page)) <>
      "#customers-header"
  end
end
