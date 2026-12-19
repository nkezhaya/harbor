defmodule Harbor.Customers do
  @moduledoc """
  The Customers context.
  """
  import Ecto.Query
  import Harbor.Authorization

  alias Harbor.Accounts.{Scope, User}
  alias Harbor.Customers.{Address, Customer, CustomerQuery}
  alias Harbor.Repo

  @doc """
  Lists non-deleted customers for admins. Customers with a linked account
  are included only after the account is confirmed.
  """
  def list_customers(%Scope{} = scope) do
    scope
    |> customers_query()
    |> Repo.all()
  end

  @doc """
  Returns a page of customers from `list_customers/1`, newest first.

  Accepts `"page"` and `"per_page"` parameters and returns entries and
  pagination metadata as in `Harbor.Repo.paginate/2`.
  """
  def list_customers(%Scope{} = scope, params) do
    scope
    |> customers_query()
    |> order_by(desc: :inserted_at, desc: :id)
    |> Repo.paginate(CustomerQuery.new(params))
  end

  defp customers_query(scope) do
    ensure_admin!(scope)

    Customer
    |> join(:left, [c], u in User, on: u.id == c.user_id)
    |> where([c], is_nil(c.deleted_at))
    |> where([c, u], is_nil(c.user_id) or not is_nil(u.confirmed_at))
  end

  @doc """
  Gets a single customer.

  Raises `Ecto.NoResultsError` if the Customer does not exist.
  """
  def get_customer!(%Scope{} = scope, id) do
    Customer
    |> where([c], is_nil(c.deleted_at))
    |> Repo.get!(id)
    |> tap(&ensure_authorized!(scope, &1))
  end

  @doc """
  Gets a single customer associated with the given user.
  """
  def get_customer_for_user(%Scope{} = scope, user_id) do
    Customer
    |> Repo.get_by(user_id: user_id)
    |> tap(fn
      nil -> nil
      customer -> ensure_authorized!(scope, customer)
    end)
  end

  @doc """
  Creates a customer.
  """
  def create_customer(%Scope{} = scope, attrs) do
    ensure_admin!(scope)

    %Customer{}
    |> Customer.changeset(attrs, scope)
    |> Repo.insert()
  end

  @doc """
  Updates a customer.
  """
  def update_customer(%Scope{} = scope, %Customer{} = customer, attrs) do
    ensure_admin!(scope)

    customer
    |> Customer.changeset(attrs, scope)
    |> Repo.update()
  end

  @doc """
  Deletes a customer.
  """
  def delete_customer(%Scope{} = scope, %Customer{} = customer) do
    ensure_admin!(scope)

    customer
    |> Customer.changeset(%{deleted_at: DateTime.utc_now()}, scope)
    |> Repo.update()
  end

  @doc """
  Saves the profile information for the current scope's customer.

  This is intended for storefront flows where guests or authenticated shoppers
  provide their contact details. If the scope already has a customer record it
  is updated, otherwise a new one is created and associated to the scope's user
  when available.
  """
  def save_customer_profile(%Scope{customer: %Customer{} = customer} = scope, attrs) do
    ensure_authorized!(scope, customer)

    customer
    |> Customer.changeset(attrs, scope)
    |> Repo.update()
  end

  def save_customer_profile(%Scope{} = scope, attrs) do
    scope
    |> build_customer_for_scope()
    |> Customer.changeset(attrs, scope)
    |> Repo.insert()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking customer changes.
  """
  def change_customer(%Scope{} = scope, %Customer{} = customer, attrs \\ %{}) do
    if customer.id do
      ensure_authorized!(scope, customer)
    end

    Customer.changeset(customer, attrs, scope)
  end

  defp build_customer_for_scope(%Scope{user: %{id: user_id}}) do
    %Customer{user_id: user_id}
  end

  defp build_customer_for_scope(_scope), do: %Customer{}

  ## Addresses

  def list_addresses(%Scope{} = scope) do
    if customer_id = get_in(scope.customer.id) do
      ensure_authorized!(scope, customer_id)

      Address
      |> where([a], a.customer_id == ^customer_id)
      |> Repo.all()
    else
      []
    end
  end

  def get_address!(%Scope{} = scope, id) do
    ensure_authorized!(scope, scope.customer.id)

    Address
    |> where([a], a.customer_id == ^scope.customer.id)
    |> Repo.get!(id)
  end

  def create_address(%Scope{} = scope, attrs) do
    ensure_customer!(scope)

    %Address{}
    |> Address.changeset(attrs, scope)
    |> Repo.insert()
  end

  def update_address(%Scope{} = scope, %Address{} = address, attrs) do
    ensure_authorized!(scope, address.customer_id)

    address
    |> Address.changeset(attrs, scope)
    |> Repo.update()
  end

  def delete_address(%Scope{} = scope, %Address{} = address) do
    ensure_authorized!(scope, address.customer_id)

    Repo.delete(address)
  end

  def change_address(%Scope{} = scope, %Address{} = address, attrs \\ %{}) do
    if address.id do
      ensure_authorized!(scope, address.customer_id)
    end

    Address.changeset(address, attrs, scope)
  end
end
