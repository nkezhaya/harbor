defmodule Harbor.Web.Admin.CustomerLive.IndexTest do
  use Harbor.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Harbor.CustomersFixtures

  setup :register_and_log_in_admin

  setup %{scope: scope} do
    customer = customer_fixture(scope)

    %{customer: customer}
  end

  test "lists customers without pagination when there is only one page", %{
    conn: conn,
    customer: customer
  } do
    {:ok, view, _html} = live(conn, "/admin/customers")

    assert has_element?(view, "#customers-header h1", "Listing Customers")
    assert has_element?(view, "#customers-#{customer.id}", customer.first_name)
    refute has_element?(view, "#customers-pagination")
  end

  test "patches between pages newest first and preserves the page size", %{
    conn: conn,
    scope: scope,
    customer: customer
  } do
    newest = customer_fixture(scope)
    {:ok, view, _html} = live(conn, "/admin/customers?per_page=1")

    assert has_element?(view, "#customers-#{newest.id}")
    refute has_element?(view, "#customers-#{customer.id}")
    assert has_element?(view, "#customers-pagination-previous[disabled]")
    assert has_element?(view, "#customers-pagination-page-1[aria-current=page]")

    view |> element("#customers-pagination-next") |> render_click()

    assert_patch(view, "/admin/customers?page=2&per_page=1")
    refute has_element?(view, "#customers-#{newest.id}")
    assert has_element?(view, "#customers-#{customer.id}")
    assert has_element?(view, "#customers-pagination-page-2[aria-current=page]")

    view |> element("#customers-pagination-previous") |> render_click()

    assert_patch(view, "/admin/customers?per_page=1")
    assert has_element?(view, "#customers-#{newest.id}")
    refute has_element?(view, "#customers-#{customer.id}")
  end

  test "clamps an out-of-range page to the last page", %{conn: conn, scope: scope} do
    {:ok, view, _html} = live(conn, "/admin/customers?page=999&per_page=1")

    assert has_element?(view, "#customers-#{scope.customer.id}")
    assert has_element?(view, "#customers-pagination-page-2[aria-current=page]")
    assert has_element?(view, "#customers-pagination-next[disabled]")
  end

  test "saves new customer", %{conn: conn} do
    {:ok, index_live, _html} = live(conn, "/admin/customers")

    assert {:ok, form_live, _} =
             index_live
             |> element("a", "New Customer")
             |> render_click()
             |> follow_redirect(conn, "/admin/customers/new")

    assert render(form_live) =~ "New Customer"

    assert form_live
           |> form("#customer-form", customer: invalid_attrs())
           |> render_change() =~ "can&#39;t be blank"

    assert {:ok, index_live, _html} =
             form_live
             |> form("#customer-form", customer: create_attrs())
             |> render_submit()
             |> follow_redirect(conn, "/admin/customers")

    html = render(index_live)
    assert html =~ "Customer created successfully"
    assert html =~ "First"
  end

  test "updates customer in listing", %{conn: conn, customer: customer} do
    {:ok, index_live, _html} = live(conn, "/admin/customers")

    assert {:ok, form_live, _html} =
             index_live
             |> element("#customers-#{customer.id} a", "Edit")
             |> render_click()
             |> follow_redirect(conn, "/admin/customers/#{customer.id}/edit")

    assert render(form_live) =~ "Edit Customer"

    assert form_live
           |> form("#customer-form", customer: invalid_attrs())
           |> render_change() =~ "can&#39;t be blank"

    assert {:ok, index_live, _html} =
             form_live
             |> form("#customer-form", customer: update_attrs())
             |> render_submit()
             |> follow_redirect(conn, "/admin/customers")

    html = render(index_live)
    assert html =~ "Customer updated successfully"
    assert html =~ "New First"
  end

  test "deletes customer in listing", %{conn: conn, customer: customer} do
    {:ok, index_live, _html} = live(conn, "/admin/customers")

    assert index_live |> element("#customers-#{customer.id} a", "Delete") |> render_click()
    refute has_element?(index_live, "#customers-#{customer.id}")
  end

  test "deletion refills the current page until the last page disappears", %{
    conn: conn,
    scope: scope,
    customer: customer
  } do
    newest = customer_fixture(scope)
    {:ok, view, _html} = live(conn, "/admin/customers?page=2&per_page=1")

    view |> element("#customers-#{customer.id} a", "Delete") |> render_click()

    assert has_element?(view, "#customers-#{scope.customer.id}")
    refute has_element?(view, "#customers-#{newest.id}")
    assert has_element?(view, "#customers-pagination-page-2[aria-current=page]")
    assert has_element?(view, "#customers-pagination-next[disabled]")

    view |> element("#customers-#{scope.customer.id} a", "Delete") |> render_click()

    assert_patch(view, "/admin/customers?per_page=1")
    assert has_element?(view, "#customers-#{newest.id}")
    refute has_element?(view, "#customers-pagination")
  end

  defp create_attrs do
    %{
      status: "active",
      first_name: "First",
      last_name: "Last",
      company_name: "Company, LLC",
      email: "email@example.com",
      phone: "+13334445555"
    }
  end

  defp update_attrs do
    %{
      status: "blocked",
      first_name: "New First",
      last_name: "New Last",
      company_name: "New Company, LLC",
      email: "other.email@example.com",
      phone: "+13334445556"
    }
  end

  defp invalid_attrs do
    %{
      status: nil,
      first_name: nil,
      last_name: nil,
      company_name: nil,
      email: nil,
      phone: nil,
      deleted_at: nil
    }
  end
end
