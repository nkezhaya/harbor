defmodule Harbor.Customers.CustomerQuery do
  @moduledoc """
  Casts pagination parameters for customer listings.
  """
  use Harbor.Schema

  @primary_key false
  embedded_schema do
    field :page, :integer, default: 1
    field :per_page, :integer, default: 20
  end

  @type t() :: %__MODULE__{}

  @spec new(map()) :: t()
  def new(params) do
    %__MODULE__{}
    |> cast(params, __MODULE__.__schema__(:fields))
    |> apply_changes()
  end
end
