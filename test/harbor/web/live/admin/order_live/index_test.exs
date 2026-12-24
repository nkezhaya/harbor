defmodule Harbor.Web.Admin.OrderLive.IndexTest do
  use Harbor.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Harbor.OrdersFixtures

  setup :register_and_log_in_admin

  test "defaults to open orders and includes delivered and canceled orders under All", %{
    conn: conn,
    scope: scope
  } do
    open = for status <- [:pending, :paid, :shipped], do: order_fixture(scope, %{status: status})
    closed = for status <- [:delivered, :canceled], do: order_fixture(scope, %{status: status})
    draft = order_fixture(scope, %{status: :draft})

    {:ok, view, _html} = live(conn, "/admin/orders")

    assert has_element?(view, "#order-tab-open[aria-current=page]", "Open")

    for order <- open do
      assert has_element?(view, "#orders-#{order.id}", order.number)
    end

    for order <- [draft | closed] do
      refute has_element?(view, "#orders-#{order.id}")
    end

    view |> element("#order-tab-all", "All") |> render_click()
    assert_patch(view, "/admin/orders?status=all")
    assert has_element?(view, "#order-tab-all[aria-current=page]")

    for order <- open ++ closed do
      assert has_element?(view, "#orders-#{order.id}")
    end

    refute has_element?(view, "#orders-#{draft.id}")
  end

  test "each status tab shows only matching orders", %{conn: conn, scope: scope} do
    tabs = [
      pending: "Awaiting payment",
      paid: "Awaiting fulfillment",
      shipped: "In transit",
      delivered: "Delivered",
      canceled: "Canceled"
    ]

    orders = for {status, _} <- tabs, do: order_fixture(scope, %{status: status})
    {:ok, view, _html} = live(conn, "/admin/orders")

    for order <- orders do
      view |> element("#order-tab-#{order.status}", tabs[order.status]) |> render_click()
      assert_patch(view, "/admin/orders?status=#{order.status}")
      assert has_element?(view, "#order-tab-#{order.status}[aria-current=page]")
      assert has_element?(view, "#orders-#{order.id}:only-child")
    end
  end

  test "keeps historical orders accessible when no orders are open", %{conn: conn, scope: scope} do
    order = order_fixture(scope, %{status: :canceled})
    {:ok, view, _html} = live(conn, "/admin/orders")

    assert has_element?(view, "#orders-no-results", "No open orders.")
    view |> element("#order-tab-canceled") |> render_click()
    assert has_element?(view, "#orders-#{order.id}")

    view |> element("#order-tab-open") |> render_click()
    assert_patch(view, "/admin/orders")
    refute has_element?(view, "#orders-#{order.id}")
  end

  test "navigates to show page", %{conn: conn, scope: scope} do
    order = order_fixture(scope)
    {:ok, index_live, _html} = live(conn, "/admin/orders")

    assert {:ok, show_live, _html} =
             index_live
             |> element("#orders-#{order.id}")
             |> render_click()
             |> follow_redirect(conn, "/admin/orders/#{order.id}")

    assert has_element?(show_live, "h1", order.number)
  end

  test "navigates to new order form", %{conn: conn} do
    {:ok, index_live, _html} = live(conn, "/admin/orders")

    assert {:ok, form_live, _html} =
             index_live
             |> element("a", "New Order")
             |> render_click()
             |> follow_redirect(conn, "/admin/orders/new")

    assert has_element?(form_live, "#order-form")
  end
end
