defmodule Harbor.Web.PathHelpers do
  @moduledoc """
  Path helper functions for Harbor routes.
  """

  import Phoenix.VerifiedRoutes, only: [unverified_path: 4]

  @doc """
  Returns the path for the given admin route with optional query parameters.

  ## Examples

      admin_path(@socket)                    #=> "/admin"
      admin_path(@socket, "/products")       #=> "/admin/products"
      admin_path(conn, "/products/new")      #=> "/admin/products/new"
      admin_path(conn, "/products", page: 2) #=> "/admin/products?page=2"
  """
  def admin_path(socket_or_conn, path \\ "", params \\ %{})

  def admin_path(%Phoenix.LiveView.Socket{router: router} = socket, path, params) do
    unverified_path(socket, router, router.__harbor_prefix__() <> path, params)
  end

  def admin_path(%Plug.Conn{} = conn, path, params) do
    router = Phoenix.Controller.router_module(conn)
    unverified_path(conn, router, router.__harbor_prefix__() <> path, params)
  end

  @doc """
  Generates a full URL from a path string.

  Uses the endpoint from the socket or conn to build the base URL.

  ## Examples

      url(@socket, "/users/settings")  #=> "https://example.com/users/settings"
      url(conn, "/users/log-in")       #=> "https://example.com/users/log-in"
  """
  def url(%Phoenix.LiveView.Socket{endpoint: endpoint}, path),
    do: endpoint.url() <> path

  def url(%Plug.Conn{} = conn, path),
    do: Phoenix.Controller.endpoint_module(conn).url() <> path
end
