defmodule Harbor.CheckoutTest do
  use Harbor.DataCase, async: true

  import Mox
  import Harbor.CatalogFixtures

  import Harbor.{
    AccountsFixtures,
    CartsFixtures,
    CustomersFixtures,
    ShippingFixtures
  }

  alias Harbor.Accounts.Scope
  alias Harbor.{Billing, Carts, Checkout, Currency, Customers, Orders, Settings}
  alias Harbor.Carts.Cart
  alias Harbor.Checkout.Session
  alias Harbor.Orders.Order

  setup do
    scope = guest_scope_fixture(customer: false)
    cart = cart_fixture(scope)
    variant = variant_fixture()
    cart_item = cart_item_fixture(cart, %{variant_id: variant.id})

    [scope: scope, cart: cart, cart_item: cart_item, variant: variant]
  end

  describe "create_session/2" do
    test "creates a draft order and active session", %{
      scope: scope,
      cart: cart,
      cart_item: cart_item,
      variant: variant
    } do
      {:ok, session} = Checkout.create_session(scope, cart)

      assert %Session{status: :active, order_id: order_id} = session
      assert order_id
      assert session.expires_at

      order = Repo.get!(Order, order_id) |> Repo.preload(:items)
      assert order.cart_id == cart.id
      assert order.status == :draft

      assert [%{variant_id: variant_id, quantity: quantity, price: price}] = order.items
      assert variant_id == variant.id
      assert quantity == cart_item.quantity
      assert price == variant.price
    end

    test "rejects carts with disabled variants" do
      scope = guest_scope_fixture(customer: false)
      cart = cart_fixture(scope)
      product = product_with_options_fixture([{"Size", ["S", "M"]}], %{name: "Shirt"})
      variant = Enum.find(product.variants, & &1.enabled)

      cart_item_fixture(cart, %{variant_id: variant.id})

      variant
      |> Harbor.Catalog.Variant.changeset(%{enabled: false})
      |> Repo.update!()

      assert {:error, changeset} = Checkout.create_session(scope, cart)

      assert errors_on(changeset).base == [
               "#{product.name} is no longer available"
             ]
    end

    test "adds errors for all disabled variants in the cart" do
      scope = guest_scope_fixture(customer: false)
      cart = cart_fixture(scope)
      shirt = variant_fixture(name: "shirt")
      hat = variant_fixture(name: "hat")

      cart_item_fixture(cart, %{variant_id: shirt.id})
      cart_item_fixture(cart, %{variant_id: hat.id})

      shirt
      |> Harbor.Catalog.Variant.changeset(%{enabled: false})
      |> Repo.update!()

      hat
      |> Harbor.Catalog.Variant.changeset(%{enabled: false})
      |> Repo.update!()

      assert {:error, changeset} = Checkout.create_session(scope, cart)

      errors = errors_on(changeset).base
      assert [_, _] = errors
      assert "shirt is no longer available" in errors
      assert "hat is no longer available" in errors
    end

    test "creates a new session per checkout", %{scope: scope, cart: cart} do
      {:ok, session} = Checkout.create_session(scope, cart)
      {:ok, other_session} = Checkout.create_session(scope, cart)

      refute session.id == other_session.id
      refute session.order_id == other_session.order_id
    end
  end

  describe "update_session/3" do
    test "updates the session when the scope owns the order cart" do
      scope = guest_scope_fixture()
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:ok, updated} = Checkout.update_session(scope, session, %{current_step: :review})

      assert updated.current_step == :review
      assert updated.order.cart_id == cart.id
    end

    test "rejects stale session updates", %{cart: cart, scope: scope} do
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:ok, _updated} = Checkout.update_session(scope, session, %{current_step: :review})

      assert_raise Ecto.StaleEntryError, fn ->
        Checkout.update_session(scope, session, %{current_step: :contact})
      end

      assert Repo.get!(Session, session.id).current_step == :review
    end

    test "raises when the scope does not own the order cart", %{cart: cart, scope: scope} do
      {:ok, session} = Checkout.create_session(scope, cart)
      other_scope = guest_scope_fixture(customer: false)

      assert_raise Harbor.UnauthorizedError, fn ->
        Checkout.update_session(other_scope, session, %{status: :completed})
      end
    end
  end

  describe "complete_contact_step/3" do
    test "saves the customer and returns the scope and session" do
      scope = guest_scope_fixture(customer: false)
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      params = %{
        "email" => "contact@example.com",
        "first_name" => "Jane",
        "last_name" => "Doe",
        "phone" => "555-0100"
      }

      assert {:ok, session, updated_scope} =
               Checkout.complete_contact_step(scope, session, params)

      assert updated_scope.customer.email == "contact@example.com"
      assert session.id
    end

    test "returns a changeset when validation fails" do
      scope = guest_scope_fixture(customer: false)
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:error, %Ecto.Changeset{}} =
               Checkout.complete_contact_step(scope, session, %{"email" => nil})
    end
  end

  describe "complete_shipping_step/3" do
    test "creates a shipping address and attaches it to the order" do
      scope = guest_scope_fixture()
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      params = Map.put(shipping_params(), "address_country", "CA")

      assert {:ok, session} = Checkout.complete_shipping_step(scope, session, params)

      assert %Harbor.Customers.Address{} = session.order.shipping_address
      assert session.order.shipping_address_id == session.order.shipping_address.id
      assert session.order.shipping_address.first_name == "Jane"
      assert session.order.shipping_address.last_name == "Doe"
      assert session.order.shipping_address.customer_id == scope.customer.id
      assert session.order.address_name == "Jane Doe"
      assert session.order.address_line1 == "1 Main St"
      assert session.order.address_line2 == "Unit 2"
      assert session.order.address_city == "Portland"
      assert session.order.address_region == "OR"
      assert session.order.address_postal_code == "97205"
      assert session.order.address_country == "US"
      assert session.order.address_phone == "555-0100"
    end

    test "refreshes the snapshot only after a successful resubmission of the same address" do
      scope = guest_scope_fixture()
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      address = session.order.shipping_address

      assert {:error, changeset} =
               Checkout.complete_shipping_step(scope, session, %{
                 "phone" => "",
                 "line1" => "Invalid"
               })

      assert errors_on(changeset).phone == ["can't be blank"]
      assert Repo.get!(Order, session.order.id).address_line1 == "1 Main St"

      params = %{
        "first_name" => "New",
        "last_name" => "Name",
        "line1" => "New Street",
        "line2" => "",
        "city" => "New City",
        "region" => "OR",
        "postal_code" => "97205",
        "country" => "US",
        "phone" => "555-1111"
      }

      assert {:ok, session} = Checkout.complete_shipping_step(scope, session, params)

      assert session.order.shipping_address_id == address.id
      assert session.order.shipping_address.first_name == "New"
      assert session.order.shipping_address.last_name == "Name"
      assert session.order.address_name == "New Name"
      assert session.order.address_line1 == "New Street"
      refute session.order.address_line2
      assert session.order.address_city == "New City"
      assert session.order.address_phone == "555-1111"
      assert [_] = Customers.list_addresses(scope)
    end

    test "rejects an identical stale resubmission and rolls back the address update" do
      scope = guest_scope_fixture()
      {:ok, session} = Checkout.create_session(scope, cart_fixture(scope))
      {:ok, stale} = Checkout.complete_shipping_step(scope, session, shipping_params())
      {:ok, current} = Checkout.complete_shipping_step(scope, stale, %{"line1" => "New Street"})

      assert_raise Ecto.StaleEntryError, fn ->
        Checkout.complete_shipping_step(scope, stale, shipping_params())
      end

      order = Checkout.reload_session(current).order
      assert order.address_line1 == "New Street"
      assert order.shipping_address.line1 == "New Street"
    end

    test "uses the latest address book fields on partial resubmission" do
      scope = guest_scope_fixture()
      {:ok, session} = Checkout.create_session(scope, cart_fixture(scope))
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())

      {:ok, address} =
        Customers.update_address(scope, session.order.shipping_address, %{line2: nil})

      assert {:ok, updated} =
               Checkout.complete_shipping_step(scope, session, %{"phone" => "555-1111"})

      assert updated.order.shipping_address_id == address.id
      assert updated.order.address_phone == "555-1111"
      refute updated.order.address_line2
      refute updated.order.shipping_address.line2
    end

    test "replaces an address deleted since the session was loaded" do
      scope = guest_scope_fixture()
      {:ok, session} = Checkout.create_session(scope, cart_fixture(scope))
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      {:ok, address} = Customers.delete_address(scope, session.order.shipping_address)
      params = Map.put(shipping_params(), "line1", "New Street")

      assert {:ok, updated} = Checkout.complete_shipping_step(scope, session, params)
      refute updated.order.shipping_address_id == address.id
      assert updated.order.shipping_address.line1 == "New Street"
      assert updated.order.address_line1 == "New Street"
    end

    test "rejects shipping changes after submission when the address book entry was deleted" do
      Settings.update(Scope.for_system(), %{
        delivery_enabled: false,
        payments_enabled: false,
        tax_enabled: false
      })

      scope = user_scope_fixture()
      cart = cart_fixture(scope)
      cart_item_fixture(cart, %{variant_id: variant_fixture().id})
      {:ok, session} = Checkout.create_session(scope, cart)
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      {:ok, order} = Checkout.submit_checkout(scope, session)
      {:ok, _address} = Customers.delete_address(scope, session.order.shipping_address)
      session = Checkout.reload_session(session)

      assert {:error, %Ecto.Changeset{}} =
               Checkout.complete_shipping_step(scope, session, shipping_params())

      assert Customers.list_addresses(scope) == []
      refute Repo.reload!(order).shipping_address_id
    end

    test "returns a changeset when validation fails" do
      scope = guest_scope_fixture()
      cart = cart_fixture(scope)
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:error, %Ecto.Changeset{}} =
               Checkout.complete_shipping_step(scope, session, %{
                 "first_name" => nil,
                 "last_name" => "Doe"
               })

      order = Repo.get!(Order, session.order.id)
      refute order.shipping_address_id
      assert Customers.list_addresses(scope) == []
    end
  end

  describe "complete_delivery_step/3" do
    test "persists the selected delivery method on the order" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 15)})

      assert {:ok, session} =
               Checkout.complete_delivery_step(scope, session, %{
                 "delivery_method_id" => delivery_method.id
               })

      assert session.order.delivery_method_id == delivery_method.id
      assert session.order.delivery_method.id == delivery_method.id

      assert Money.equal?(
               Checkout.build_pricing(session.order).shipping_price,
               delivery_method.price
             )
    end

    test "returns a changeset when no delivery method is selected" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      delivery_method_fixture()

      assert {:error, changeset} = Checkout.complete_delivery_step(scope, session, %{})
      assert errors_on(changeset).delivery_method_id == ["can't be blank"]
      refute Repo.get!(Order, session.order.id).delivery_method_id
    end

    test "rejects delivery selection when delivery is not part of the checkout steps" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture(%{physical_product: false})
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)
      delivery_method = delivery_method_fixture()

      assert {:error, changeset} =
               Checkout.complete_delivery_step(scope, session, %{
                 "delivery_method_id" => delivery_method.id
               })

      assert errors_on(changeset).base == ["Delivery is not available for this checkout."]
      refute Repo.get!(Order, session.order.id).delivery_method_id
    end

    test "rejects delivery selection when delivery is disabled" do
      Settings.update(Scope.for_system(), %{delivery_enabled: false})

      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      delivery_method = delivery_method_fixture()

      assert {:error, changeset} =
               Checkout.complete_delivery_step(scope, session, %{
                 "delivery_method_id" => delivery_method.id
               })

      assert errors_on(changeset).base == ["Delivery is not available for this checkout."]
      refute Repo.get!(Order, session.order.id).delivery_method_id
    end

    test "rejects a linked address without a shipping snapshot" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)
      delivery_method = delivery_method_fixture()

      address = address_fixture(scope)

      {:ok, _order} =
        Orders.update_order(scope, session.order, %{shipping_address_id: address.id})

      session = Checkout.reload_session(session)
      refute Checkout.build_pricing(session.order).meta.shipping_address
      refute Harbor.Checkout.DefaultCallbacks.tax_address(scope, session)
      assert {:error, changeset} = Checkout.submit_checkout(scope, session)
      assert errors_on(changeset).shipping_address_id == ["can't be blank"]

      assert {:error, changeset} =
               Checkout.complete_delivery_step(scope, session, %{
                 "delivery_method_id" => delivery_method.id
               })

      assert errors_on(changeset).base == [
               "Complete the previous checkout steps before selecting a delivery method."
             ]

      refute Repo.get!(Order, session.order.id).delivery_method_id
    end

    test "returns a validation error when the selected delivery method was deleted" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      delivery_method = delivery_method_fixture()
      assert {:ok, _delivery_method} = Harbor.Shipping.delete_delivery_method(delivery_method)

      assert {:error, changeset} =
               Checkout.complete_delivery_step(scope, session, %{
                 "delivery_method_id" => delivery_method.id
               })

      assert errors_on(changeset).delivery_method_id == ["does not exist"]
      refute Repo.get!(Order, session.order.id).delivery_method_id
    end
  end

  describe "checkout_steps/3" do
    test "includes contact, shipping, and payment when required", %{scope: scope, cart: cart} do
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)
      pricing = Checkout.build_pricing(session.order)

      assert Checkout.checkout_steps(scope, session.order, pricing) ==
               [:contact, :shipping, :delivery, :payment, :review]
    end

    test "omits delivery and payment when not required" do
      scope = user_scope_fixture()
      cart = cart_fixture(scope)

      variant =
        variant_fixture(%{
          physical_product: false,
          variants: [
            %{
              sku: "sku-#{System.unique_integer()}",
              price: Money.new(:USD, 0),
              inventory_policy: :track_strict,
              quantity_available: 10,
              enabled: true
            }
          ]
        })

      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)
      pricing = Checkout.build_pricing(session.order)

      assert Checkout.checkout_steps(scope, session.order, pricing) == [:review]
    end
  end

  describe "ensure_valid_current_step!/3" do
    test "rewinds to the first incomplete step and persists it", %{scope: scope, cart: cart} do
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)
      pricing = Checkout.build_pricing(session.order)
      steps = Checkout.checkout_steps(scope, session.order, pricing)
      {:ok, session} = Checkout.update_session(scope, session, %{current_step: :review})

      updated = Checkout.ensure_valid_current_step!(scope, session, steps)

      assert updated.current_step == :contact
      assert Repo.get!(Session, session.id).current_step == :contact
    end

    test "treats delivery as complete once a delivery method is selected" do
      user = user_fixture()
      scope = Scope.for_user(user)
      customer_fixture(scope, %{email: user.email})
      scope = Scope.for_user(user)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 15)})

      {:ok, session} =
        Checkout.complete_delivery_step(scope, session, %{delivery_method_id: delivery_method.id})

      pricing = Checkout.build_pricing(session.order)
      steps = Checkout.checkout_steps(scope, session.order, pricing)
      {:ok, session} = Checkout.update_session(scope, session, %{current_step: :review})

      updated = Checkout.ensure_valid_current_step!(scope, session, steps)

      assert updated.current_step == :payment
      assert Repo.get!(Session, session.id).current_step == :payment
    end
  end

  describe "update_tax_calculation/2" do
    test "reuses the calculation for equivalent addresses and recalculates when the country changes",
         %{scope: scope, cart: cart} do
      {:ok, session} = Checkout.create_session(scope, cart)

      for address <- [
            %{country: "US"},
            %{country: "US", region: nil, postal_code: nil},
            %{country: "CA"}
          ] do
        expect(Harbor.CheckoutCallbacksMock, :tax_address, fn ^scope, _session -> address end)
      end

      for {country, amount} <- [{"US", 100}, {"CA", 200}] do
        expect(Harbor.Tax.TaxProviderMock, :calculate_taxes, fn request, _key ->
          assert request.customer_details.address.country == country
          {:ok, %{id: "tax-#{country}", amount: amount, line_items: []}}
        end)
      end

      assert {:ok, original} = Checkout.update_tax_calculation(scope, session)
      assert {:ok, cached} = Checkout.update_tax_calculation(scope, session)
      assert cached.current_tax_calculation.id == original.current_tax_calculation.id

      assert {:ok, recalculated} = Checkout.update_tax_calculation(scope, session)
      assert recalculated.current_tax_calculation.amount == 200
    end
  end

  describe "submit_checkout/2" do
    test "requires a shipping address for physical products when address collection is enabled" do
      Settings.update(Scope.for_system(), %{
        address_enabled: true,
        delivery_enabled: false,
        payments_enabled: false,
        tax_enabled: false
      })

      scope = user_scope_fixture()
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      {:ok, order} = Orders.update_order(scope, session.order, %{address_country: "US"})
      refute Repo.reload!(order).address_country
      session = Checkout.reload_session(session)

      assert {:error, changeset} = Checkout.submit_checkout(scope, session)
      assert errors_on(changeset).shipping_address_id == ["can't be blank"]
      assert Repo.get!(Session, session.id).status == :active
      assert Repo.get!(Cart, cart.id).status == :active
    end

    test "uses the accepted destination after an address edit without optional integrations" do
      Settings.update(Scope.for_system(), %{
        address_enabled: true,
        delivery_enabled: false,
        payments_enabled: false,
        tax_enabled: false
      })

      scope = guest_scope_fixture(customer: false)
      cart = cart_fixture(scope)
      variant = variant_fixture()
      cart_item_fixture(cart, %{variant_id: variant.id, quantity: 2})
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:ok, session, scope} =
               Checkout.complete_contact_step(scope, session, %{"email" => "buyer@example.com"})

      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())

      assert {:ok, _address} =
               Customers.update_address(scope, session.order.shipping_address, %{
                 line1: "99 New St",
                 city: "Seattle",
                 region: "WA",
                 postal_code: "98101"
               })

      session = Checkout.reload_session(session)

      assert Checkout.build_pricing(session.order).meta.shipping_address == %{
               city: "Portland",
               region: "OR",
               postal_code: "97205",
               country: "US"
             }

      assert Harbor.Checkout.DefaultCallbacks.tax_address(scope, session) == %{
               region: "OR",
               postal_code: "97205",
               country: "US"
             }

      assert {:ok, order} = Checkout.submit_checkout(scope, session)

      assert order.status == :pending
      assert order.email == "buyer@example.com"
      assert order.address_name == "Jane Doe"
      assert order.address_line1 == "1 Main St"
      assert order.address_city == "Portland"
      assert order.address_region == "OR"
      assert order.address_postal_code == "97205"
      assert order.address_country == "US"
      assert order.address_phone == "555-0100"
      assert Money.equal?(order.shipping_price, Money.zero(:USD))
      assert Money.equal?(order.tax, Money.zero(:USD))
      refute order.delivery_method_id
      refute Billing.get_payment_profile(scope, scope.customer.id)
      assert Repo.get!(Session, session.id).status == :completed
      assert Repo.get!(Cart, cart.id).status == :checked_out

      new_cart = Carts.fetch_or_create_active_cart(scope)
      assert new_cart.status == :active
      refute new_cart.id == cart.id
    end

    test "does not require a shipping address for nonphysical products" do
      Settings.update(Scope.for_system(), %{
        address_enabled: true,
        delivery_enabled: false,
        payments_enabled: false,
        tax_enabled: false
      })

      scope = user_scope_fixture()
      cart = cart_fixture(scope)
      variant = variant_fixture(%{physical_product: false})
      cart_item_fixture(cart, %{variant_id: variant.id})
      {:ok, session} = Checkout.create_session(scope, cart)

      assert {:ok, order} = Checkout.submit_checkout(scope, session)
      assert order.status == :pending
      refute order.shipping_address_id
    end

    test "a missing tax address prevents an otherwise valid submission" do
      Settings.update(Scope.for_system(), %{tax_enabled: true, address_enabled: false})
      scope = user_scope_fixture()
      cart = cart_fixture(scope)
      cart_item_fixture(cart, %{variant_id: variant_fixture().id})
      {:ok, session} = Checkout.create_session(scope, cart)

      expect(
        Harbor.CheckoutCallbacksMock,
        :tax_address,
        &Harbor.Checkout.DefaultCallbacks.tax_address/2
      )

      assert {:error, :missing_tax_address} = Checkout.submit_checkout(scope, session)
      assert Repo.get!(Session, session.id).status == :active
      assert Repo.get!(Cart, cart.id).status == :active
    end

    test "updates the order snapshots and completes the session" do
      # Build catalog and cart
      variant = variant_fixture()
      user = user_fixture()
      scope = user_scope_fixture(user)
      cart = cart_fixture(scope)
      cart_item_fixture(cart, %{variant_id: variant.id, quantity: 2})

      # Shipping method
      delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 15)})

      {:ok, session} = Checkout.create_session(scope, cart)
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())

      {:ok, session} =
        Checkout.complete_delivery_step(scope, session, %{delivery_method_id: delivery_method.id})

      order = session.order
      shipping = order.shipping_address

      expect(Harbor.CheckoutCallbacksMock, :tax_address, fn ^scope, prepared ->
        refute Harbor.TestRepo.in_transaction?()
        assert prepared.order.id == order.id
        assert prepared.order.shipping_address.id == shipping.id
        assert [item] = prepared.order.items
        assert item.variant.id == variant.id
        %{country: "CA"}
      end)

      expect(Harbor.Tax.TaxProviderMock, :calculate_taxes, fn request, _key ->
        assert request.currency == Currency.code()

        assert request.customer_details == %{
                 address: %{country: "CA", region: nil, postal_code: nil},
                 address_source: "shipping"
               }

        {:ok, %{id: "taxid", amount: 1000, line_items: []}}
      end)

      assert {:ok, %Order{} = order} = Checkout.submit_checkout(scope, session)

      # Subtotal is variant.price * quantity, tax from provider, total computed in app
      assert order.shipping_address_id == shipping.id
      assert order.address_country == "US"
      assert order.email == user.email
      assert order.delivery_method_name == delivery_method.name
      assert Money.equal?(order.subtotal, Money.mult!(variant.price, 2))
      assert Money.equal?(order.shipping_price, delivery_method.price)
      assert Money.equal?(order.tax, Money.new(:USD, 10))
      assert order.status == :pending

      expected_total =
        order.subtotal
        |> Money.add!(order.shipping_price)
        |> Money.add!(order.tax)

      assert Money.equal?(order.total_price, expected_total)

      # Order items snapshot
      order = Repo.preload(order, :items)
      assert [item] = order.items
      assert item.variant_id == variant.id
      assert item.quantity == 2
      assert Money.equal?(item.price, variant.price)

      # Session is marked completed and linked to order
      session = Repo.get!(Session, session.id)
      assert session.status == :completed
      assert session.order_id == order.id
    end

    test "rejects checkout when an item variant was disabled after the session was created" do
      user = user_fixture()
      scope = user_scope_fixture(user)
      cart = cart_fixture(scope)
      product = product_with_options_fixture([{"Size", ["S", "M"]}], %{name: "Shirt"})
      variant = Enum.find(product.variants, & &1.enabled)
      cart_item_fixture(cart, %{variant_id: variant.id, quantity: 1})
      delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 1)})

      {:ok, session} = Checkout.create_session(scope, cart)
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())

      {:ok, session} =
        Checkout.complete_delivery_step(scope, session, %{delivery_method_id: delivery_method.id})

      variant
      |> Harbor.Catalog.Variant.changeset(%{enabled: false})
      |> Repo.update!()

      assert {:error, changeset} = Checkout.submit_checkout(scope, session)

      assert errors_on(changeset).base == [
               "#{product.name} is no longer available"
             ]
    end

    test "returns the same order on retry after the address book entry is deleted" do
      variant = variant_fixture()
      user = user_fixture()
      scope = user_scope_fixture(user)
      cart = cart_fixture(scope)
      cart_item_fixture(cart, %{variant_id: variant.id, quantity: 1})
      delivery_method = delivery_method_fixture(%{price: Money.new(:USD, 1)})

      {:ok, session} = Checkout.create_session(scope, cart)
      {:ok, session} = Checkout.complete_shipping_step(scope, session, shipping_params())
      address = session.order.shipping_address
      assert {:ok, _address} = Customers.delete_address(scope, address)

      {:ok, session} =
        Checkout.complete_delivery_step(scope, session, %{delivery_method_id: delivery_method.id})

      expect(
        Harbor.CheckoutCallbacksMock,
        :tax_address,
        &Harbor.Checkout.DefaultCallbacks.tax_address/2
      )

      expect(Harbor.Tax.TaxProviderMock, :calculate_taxes, fn request, _key ->
        assert request.customer_details.address ==
                 Map.take(address, [:country, :region, :postal_code])

        {:ok, %{id: "taxid", amount: 1000, line_items: []}}
      end)

      assert Checkout.build_pricing(session.order).meta.shipping_address ==
               Map.take(address, [:city, :country, :region, :postal_code])

      assert {:ok, order1} = Checkout.submit_checkout(scope, session)
      refute order1.shipping_address_id
      assert order1.address_line1 == address.line1
      assert {:ok, order2} = Checkout.submit_checkout(scope, session)
      assert order1.id == order2.id
    end
  end

  defp shipping_params do
    %{
      "first_name" => "Jane",
      "last_name" => "Doe",
      "line1" => "1 Main St",
      "line2" => "Unit 2",
      "city" => "Portland",
      "region" => "OR",
      "postal_code" => "97205",
      "country" => "US",
      "phone" => "555-0100"
    }
  end
end
