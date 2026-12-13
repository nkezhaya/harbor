defmodule Harbor.Web.CheckoutLive.ReceiptTest do
  use Harbor.ConnCase, async: true

  import Harbor.{CartsFixtures, CatalogFixtures, CustomersFixtures, ShippingFixtures}
  import Mox
  import Phoenix.LiveViewTest

  alias Harbor.Accounts.Scope
  alias Harbor.{Checkout, Customers, Settings, Shipping}
  alias Harbor.Checkout.Session
  alias Harbor.Orders.Order

  test "renders receipt details for the owning authenticated customer", %{conn: conn} do
    user = Harbor.AccountsFixtures.user_fixture()
    conn = log_in_user(conn, user)
    scope = Scope.for_user(user)
    customer_fixture(scope, %{email: user.email})
    scope = Scope.for_user(user)

    {session, order} = completed_checkout(scope)

    {:ok, view, _html} = live(conn, "/checkout/#{session.id}/receipt")

    assert has_element?(view, "main > #checkout-receipt")
    assert has_element?(view, "#receipt-order-number", order.number)
    assert has_element?(view, "#receipt-order-status")
    assert has_element?(view, "#receipt-delivery-method")
    assert has_element?(view, "#receipt-total")
    assert has_element?(view, "#receipt-summary-tax")
    assert has_element?(view, "#receipt-summary-shipping")

    [item | _] = order.items
    assert has_element?(view, "#receipt-item-#{item.id}")
    assert has_element?(view, "#receipt-shipping-address")
  end

  test "renders historical snapshots after delivery details are changed and deleted", %{
    conn: conn
  } do
    scope = guest_scope_fixture(customer: false)
    cart = cart_fixture(scope)
    customer = customer_fixture(scope)
    checkout_scope = Scope.attach_customer(scope, customer)
    {session, order} = completed_checkout(checkout_scope, cart)

    order = Repo.preload(order, [:shipping_address, :delivery_method], force: true)
    changed_delivery_name = unique_delivery_method_name()

    assert {:ok, changed_address} =
             Customers.update_address(checkout_scope, order.shipping_address, %{
               first_name: "Changed",
               last_name: "Recipient",
               line1: "99 New Address"
             })

    assert {:ok, changed_delivery_method} =
             Shipping.update_delivery_method(order.delivery_method, %{
               name: changed_delivery_name,
               price: Money.new(:USD, 99)
             })

    conn = init_test_session(conn, %{"guest_session_token" => scope.session_token})
    {:ok, changed_view, _html} = live(conn, "/checkout/#{session.id}/receipt")
    assert_historical_delivery_details(changed_view, order, changed_delivery_name)

    assert {:ok, _address} = Customers.delete_address(checkout_scope, changed_address)
    assert {:ok, _delivery_method} = Shipping.delete_delivery_method(changed_delivery_method)

    stored_order = Repo.get!(Order, order.id)
    refute stored_order.shipping_address_id
    refute stored_order.delivery_method_id

    {:ok, deleted_view, _html} = live(conn, "/checkout/#{session.id}/receipt")
    assert_historical_delivery_details(deleted_view, order, changed_delivery_name)
  end

  test "renders historical totals after delivery and tax are disabled", %{conn: conn} do
    scope = guest_scope_fixture(customer: false)
    cart = cart_fixture(scope)
    customer = customer_fixture(scope)
    checkout_scope = Scope.attach_customer(scope, customer)
    {session, order} = completed_checkout(checkout_scope, cart)

    assert {:ok, _settings} =
             Settings.update(Scope.for_system(), %{
               delivery_enabled: false,
               tax_enabled: false
             })

    conn = init_test_session(conn, %{"guest_session_token" => scope.session_token})
    {:ok, view, _html} = live(conn, "/checkout/#{session.id}/receipt")

    assert has_element?(view, "#receipt-delivery-method", order.delivery_method_name)
    assert has_element?(view, "#receipt-summary-tax", Money.to_string!(order.tax))

    assert has_element?(
             view,
             "#receipt-summary-shipping",
             Money.to_string!(order.shipping_price)
           )

    assert has_element?(view, "#receipt-total", Money.to_string!(order.total_price))
  end

  test "renders the receipt for the owning guest session token", %{conn: conn} do
    scope = guest_scope_fixture(customer: false)
    cart = cart_fixture(scope)
    customer = customer_fixture(scope)
    checkout_scope = Scope.attach_customer(scope, customer)
    {session, order} = completed_checkout(checkout_scope, cart)
    conn = init_test_session(conn, %{"guest_session_token" => scope.session_token})

    {:ok, view, _html} = live(conn, "/checkout/#{session.id}/receipt")

    assert has_element?(view, "#checkout-receipt")
    assert has_element?(view, "#receipt-order-number", order.number)
  end

  test "redirects another customer and an authenticated user without a customer", %{conn: conn} do
    owner = Harbor.AccountsFixtures.user_fixture()
    owner_scope = Scope.for_user(owner)
    customer_fixture(owner_scope, %{email: owner.email})
    owner_scope = Scope.for_user(owner)
    {session, _order} = completed_checkout(owner_scope)

    other_user = Harbor.AccountsFixtures.user_fixture()
    other_scope = Scope.for_user(other_user)
    customer_fixture(other_scope, %{email: other_user.email})

    assert {:error, {:live_redirect, %{to: "/cart"}}} =
             live(log_in_user(conn, other_user), "/checkout/#{session.id}/receipt")

    user_without_customer = Harbor.AccountsFixtures.user_fixture()

    assert {:error, {:live_redirect, %{to: "/cart"}}} =
             live(log_in_user(conn, user_without_customer), "/checkout/#{session.id}/receipt")
  end

  test "redirects a guest hydrated with the same customer but a different token", %{conn: conn} do
    receipt_scope = guest_scope_fixture(customer: false)
    customer = customer_fixture(receipt_scope)
    receipt_scope = Scope.attach_customer(receipt_scope, customer)

    receipt_cart =
      cart_fixture(Scope.for_system(), %{
        customer_id: customer.id,
        session_token: receipt_scope.session_token
      })

    {session, _order} = completed_checkout(receipt_scope, receipt_cart)
    attacker_scope = guest_scope_fixture(customer: false)

    cart_fixture(Scope.for_system(), %{
      customer_id: customer.id,
      session_token: attacker_scope.session_token
    })

    conn = init_test_session(conn, %{"guest_session_token" => attacker_scope.session_token})

    assert {:error, {:live_redirect, %{to: "/cart"}}} =
             live(conn, "/checkout/#{session.id}/receipt")
  end

  test "redirects to cart when receipt is missing", %{conn: conn} do
    missing_id = Ecto.UUID.generate()

    assert {:error, {:live_redirect, %{to: "/cart"}}} =
             live(conn, "/checkout/#{missing_id}/receipt")
  end

  defp assert_historical_delivery_details(view, order, changed_delivery_name) do
    assert has_element?(view, "#receipt-shipping-address", "Bilbo Baggins")
    assert has_element?(view, "#receipt-shipping-address", "1 Bagshot Row")
    refute has_element?(view, "#receipt-shipping-address", "Changed Recipient")
    refute has_element?(view, "#receipt-shipping-address", "99 New Address")

    assert has_element?(view, "#receipt-delivery-method", order.delivery_method_name)
    refute has_element?(view, "#receipt-delivery-method", changed_delivery_name)
    assert has_element?(view, "#receipt-summary-tax", Money.to_string!(order.tax))

    assert has_element?(
             view,
             "#receipt-summary-shipping",
             Money.to_string!(order.shipping_price)
           )

    assert has_element?(view, "#receipt-total", Money.to_string!(order.total_price))
  end

  defp completed_checkout(scope, cart \\ nil) do
    variant = variant_fixture()
    cart = cart || cart_fixture(scope)
    cart_item_fixture(cart, %{variant_id: variant.id, quantity: 2})
    delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 15)})

    {:ok, session} = Checkout.create_session(scope, cart)

    session =
      if cart.customer_id do
        session
      else
        {:ok, session, _scope} =
          Checkout.complete_contact_step(scope, session, %{email: scope.customer.email})

        session
      end

    {:ok, session} =
      Checkout.complete_shipping_step(scope, session, %{
        first_name: "Bilbo",
        last_name: "Baggins",
        line1: "1 Bagshot Row",
        city: "Hobbiton",
        region: "OR",
        postal_code: "97205",
        country: "US",
        phone: "+1-555-0001"
      })

    {:ok, session} =
      Checkout.complete_delivery_step(scope, session, %{delivery_method_id: delivery_method.id})

    stub_with(Harbor.CheckoutCallbacksMock, Harbor.Checkout.DefaultCallbacks)

    expect(Harbor.Tax.TaxProviderMock, :calculate_taxes, fn _req, _key ->
      {:ok, %{id: "taxid", amount: 1000, line_items: []}}
    end)

    assert {:ok, order} = Checkout.submit_checkout(scope, session)

    order = Repo.preload(order, items: [variant: [:product]])
    session = Repo.get!(Session, session.id)

    {session, order}
  end
end
