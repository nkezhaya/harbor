defmodule Harbor.Web.PaginationHelpers do
  @moduledoc false

  def put_page(params, 1), do: Map.delete(params, "page")
  def put_page(params, page), do: Map.put(params, "page", page)

  def last_page_disappears?(%{page: page, per_page: per_page, total: total}) do
    page > 1 and total - 1 == (page - 1) * per_page
  end
end
