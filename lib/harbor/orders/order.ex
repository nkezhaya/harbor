defmodule Harbor.Orders.Order do
  @moduledoc """
  Ecto schema for orders with status and totals.
  """
  use Harbor.Schema
  import Money.Validate, only: [validate_money: 3]

  alias Harbor.Authorization
  alias Harbor.Carts.Cart
  alias Harbor.Currency
  alias Harbor.Customers.{Address, Customer}
  alias Harbor.Orders.OrderItem
  alias Harbor.Shipping.DeliveryMethod

  @type t() :: %__MODULE__{}

  schema "orders" do
    field :status, Ecto.Enum,
      values: [:draft, :pending, :paid, :shipped, :delivered, :canceled],
      default: :draft

    field :lock_version, :integer, default: 1
    field :number, :string
    field :email, :string

    belongs_to :billing_address, Address
    belongs_to :shipping_address, Address
    belongs_to :delivery_method, DeliveryMethod
    # Snapshotted address fields
    field :address_name, :string
    field :address_line1, :string
    field :address_line2, :string
    field :address_city, :string
    field :address_region, :string
    field :address_postal_code, :string
    field :address_country, :string
    field :address_phone, :string

    field :delivery_method_name, :string

    field :subtotal, Money.Ecto.Composite.Type, default: Currency.zero()
    field :tax, Money.Ecto.Composite.Type, default: Currency.zero()
    field :shipping_price, Money.Ecto.Composite.Type, default: Currency.zero()
    field :total_price, Money.Ecto.Composite.Type, read_after_writes: true

    field :notes, :string

    belongs_to :cart, Cart
    belongs_to :customer, Customer
    has_many :items, OrderItem

    timestamps()
  end

  @doc false
  def changeset(order, attrs, scope) do
    order
    |> cast(attrs, [
      :customer_id,
      :cart_id,
      :status,
      :number,
      :email,
      :shipping_address_id,
      :delivery_method_id,
      :address_name,
      :address_line1,
      :address_line2,
      :address_city,
      :address_region,
      :address_postal_code,
      :address_country,
      :address_phone,
      :delivery_method_name,
      :subtotal,
      :tax,
      :shipping_price,
      :notes
    ])
    |> validate_required([:status, :subtotal, :tax, :shipping_price])
    |> Currency.validate(:subtotal)
    |> Currency.validate(:tax)
    |> Currency.validate(:shipping_price)
    |> validate_non_negative_money(:subtotal)
    |> validate_non_negative_money(:tax)
    |> validate_non_negative_money(:shipping_price)
    |> cast_assoc(:items)
    |> optimistic_lock(:lock_version)
    |> validate_immutable_snapshots(order)
    |> put_new_order_number()
    |> apply_scope(scope)
    |> check_constraint(:subtotal,
      name: :subtotal_gte_zero,
      message: "must be greater than or equal to 0"
    )
    |> check_constraint(:tax, name: :tax_gte_zero, message: "must be greater than or equal to 0")
    |> check_constraint(:shipping_price,
      name: :shipping_price_gte_zero,
      message: "must be greater than or equal to 0"
    )
    |> check_constraint(:base,
      name: :totals_same_currency,
      message: "subtotal, tax, and shipping price must use the same currency"
    )
    |> unique_constraint(:number)
  end

  @doc false
  def submit_changeset(order, attrs, scope, opts \\ []) do
    order
    |> changeset(attrs, scope)
    |> denormalize_email()
    |> require_shipping_address()
    |> require_enabled_shipping_address(opts)
    |> denormalize_delivery_method()
    |> denormalize_shipping_address()
  end

  @doc false
  def delivery_changeset(order, attrs) do
    order
    |> cast(attrs, [:delivery_method_id])
    |> optimistic_lock(:lock_version)
    |> validate_required([:delivery_method_id])
    |> foreign_key_constraint(:delivery_method_id)
  end

  defp denormalize_email(changeset) do
    case get_assoc(changeset, :customer, :struct) do
      %Customer{email: email} -> put_change(changeset, :email, email)
      _ -> changeset
    end
  end

  defp denormalize_delivery_method(changeset) do
    case get_assoc(changeset, :delivery_method, :struct) do
      %DeliveryMethod{name: name} -> put_change(changeset, :delivery_method_name, name)
      _ -> changeset
    end
  end

  defp require_shipping_address(changeset) do
    case get_assoc(changeset, :delivery_method, :struct) do
      %DeliveryMethod{fulfillment_type: :ship} ->
        validate_required(changeset, [:shipping_address_id])

      _ ->
        changeset
    end
  end

  defp require_enabled_shipping_address(changeset, opts) do
    items = get_assoc(changeset, :items, :struct)
    has_physical? = Enum.any?(items, & &1.variant.product.physical_product)

    if Keyword.get(opts, :address_enabled, true) and has_physical? do
      validate_required(changeset, [:shipping_address_id])
    else
      changeset
    end
  end

  defp denormalize_shipping_address(changeset) do
    case get_assoc(changeset, :shipping_address, :struct) do
      %Address{} = address ->
        change(changeset, %{
          address_name: address_full_name(address),
          address_line1: address.line1,
          address_line2: address.line2,
          address_city: address.city,
          address_region: address.region,
          address_postal_code: address.postal_code,
          address_country: address.country,
          address_phone: address.phone
        })

      _ ->
        changeset
    end
  end

  defp address_full_name(%Address{first_name: first_name, last_name: last_name}) do
    [first_name, last_name]
    |> Enum.filter(& &1)
    |> Enum.join(" ")
  end

  defp apply_scope(changeset, %Scope{} = scope) do
    cond do
      Authorization.admin?(scope) ->
        changeset

      customer_id = get_in(scope.customer.id) ->
        put_change(changeset, :customer_id, customer_id)

      true ->
        raise Harbor.UnauthorizedError
    end
  end

  @immutable_fields [
    :number,
    :address_name,
    :address_line1,
    :address_line2,
    :address_city,
    :address_region,
    :address_postal_code,
    :address_country,
    :address_phone,
    :delivery_method_name,
    :subtotal,
    :tax,
    :shipping_price,
    :items
  ]

  defp validate_immutable_snapshots(changeset, %__MODULE__{status: :draft}) do
    changeset
  end

  defp validate_immutable_snapshots(changeset, %__MODULE__{}) do
    Enum.reduce(@immutable_fields, changeset, fn field, changeset ->
      if changed?(changeset, field) do
        add_error(changeset, field, "cannot be changed after submission")
      else
        changeset
      end
    end)
  end

  defp put_new_order_number(changeset) do
    case get_field(changeset, :number) do
      nil -> put_change(changeset, :number, random_order_number())
      _ -> changeset
    end
  end

  defp validate_non_negative_money(changeset, field) do
    case fetch_change(changeset, field) do
      {:ok, %Money{} = money} ->
        validate_money(changeset, field, greater_than_or_equal_to: Money.zero(money.currency))

      _ ->
        changeset
    end
  end

  defp random_order_number do
    digits = 9

    n =
      :crypto.strong_rand_bytes(16)
      |> :binary.decode_unsigned()
      |> rem(10 ** digits)

    :io_lib.format("R~9..0B", [n]) |> IO.iodata_to_binary()
  end
end
