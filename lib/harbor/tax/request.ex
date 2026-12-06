defmodule Harbor.Tax.Request do
  @moduledoc """
  Defines the normalized representation of data required by external tax
  providers. The struct captures shipping, customer, and line item details so
  adapters can work without depending on checkout-specific structs.
  """

  defstruct [:currency, :shipping_price, :customer_details, :line_items]

  @type line_item() :: %{
          price: non_neg_integer(),
          quantity: non_neg_integer(),
          reference: String.t(),
          tax_code_ref: String.t()
        }

  @type address() :: %{
          region: String.t() | nil,
          postal_code: String.t() | nil,
          country: String.t()
        }

  @type t() :: %__MODULE__{
          currency: :USD,
          shipping_price: non_neg_integer(),
          customer_details: %{address: address(), address_source: String.t()},
          line_items: [line_item()]
        }
end
