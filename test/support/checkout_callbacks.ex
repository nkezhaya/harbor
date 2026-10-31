defmodule Harbor.TestCheckoutCallbacks do
  use Harbor.Checkout.Callbacks

  @impl Harbor.Checkout.Callbacks
  def tax_address(scope, session) do
    super(scope, session) || %{country: "US"}
  end
end
