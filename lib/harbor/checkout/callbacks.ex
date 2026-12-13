defmodule Harbor.Checkout.Callbacks do
  @moduledoc """
  Behaviour for customizing checkout in a host application.

  `use Harbor.Checkout.Callbacks` provides overridable default implementations.
  For example, a host can add a fallback to the default `c:tax_address/2`:

      defmodule MyApp.CheckoutCallbacks do
        use Harbor.Checkout.Callbacks

        @impl true
        def tax_address(scope, session) do
          super(scope, session) || %{country: "US", region: "CA", postal_code: "94103"}
        end
      end

  The `:checkout_callbacks` configuration selects the host module:

      config :harbor, :checkout_callbacks, MyApp.CheckoutCallbacks
  """

  alias Harbor.Accounts.Scope
  alias Harbor.Checkout.Session

  @type address :: %{
          required(:country) => String.t(),
          optional(:region) => String.t() | nil,
          optional(:postal_code) => String.t() | nil
        }
  @doc """
  Returns the address used to calculate tax for the checkout.

  Receives the caller's scope and a checkout session with the order, items, and
  shipping address preloaded. Harbor calls this callback outside write
  transactions during tax preparation and submission validation.

  The default implementation returns the shipping address snapshot saved on
  the order when the shipping step was completed, or `nil` before that step.
  Editing or deleting the address book entry does not change the snapshot.
  An override can call `super(scope, session)` to obtain this default result.

  The address map has a required `:country` key and optional `:region` and
  `:postal_code` keys. Omitted optional fields are passed to the tax provider as
  `nil`. Returning `nil` prevents tax preparation.

  The returned address is used only for tax calculation; it does not update the
  order's shipping address.
  """
  @callback tax_address(Scope.t(), Session.t()) :: address() | nil

  defmacro __using__(_opts) do
    quote do
      @behaviour Harbor.Checkout.Callbacks

      @impl Harbor.Checkout.Callbacks
      def tax_address(_scope, session) do
        order = session.order

        if Harbor.Orders.Order.shipping_address_complete?(order) do
          %{
            country: order.address_country,
            region: order.address_region,
            postal_code: order.address_postal_code
          }
        end
      end

      defoverridable tax_address: 2
    end
  end
end
