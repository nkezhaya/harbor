defmodule Harbor.Schema do
  @moduledoc """
  Common Ecto schema defaults and imports used across the app.
  """
  import Ecto.Changeset

  @prefix Application.compile_env(:harbor, :schema_prefix, "harbor")

  unless is_binary(@prefix) and Regex.match?(~r/\A[A-Za-z_][A-Za-z0-9_]{0,62}\z/, @prefix) do
    raise ArgumentError,
          ":harbor, :schema_prefix must be a string of 1–63 ASCII letters, digits or underscores, starting with a letter or underscore"
  end

  def prefix, do: @prefix

  defmacro __using__(opts) do
    primary_key =
      Keyword.get(
        opts,
        :primary_key,
        {:id, :binary_id, autogenerate: false, read_after_writes: true}
      )

    quote do
      use Ecto.Schema
      import Ecto.Changeset
      import Ecto.Query, warn: false
      import Money.Sigil
      import unquote(__MODULE__), except: [prefix: 0]

      alias Harbor.Accounts.Scope

      Module.put_attribute(__MODULE__, :primary_key, unquote(Macro.escape(primary_key)))
      Module.put_attribute(__MODULE__, :foreign_key_type, :binary_id)
      Module.put_attribute(__MODULE__, :timestamps_opts, type: :utc_datetime_usec)
      Module.put_attribute(__MODULE__, :schema_prefix, unquote(@prefix))
    end
  end

  def trim_fields(changeset, fields) when is_list(fields) do
    Enum.reduce(fields, changeset, &trim_fields(&2, &1))
  end

  def trim_fields(changeset, field) when is_atom(field) do
    case get_field(changeset, field) do
      string when is_binary(string) -> put_trimmed_change(changeset, field, String.trim(string))
      _ -> changeset
    end
  end

  defp put_trimmed_change(%{empty_values: empty_values} = changeset, field, value) do
    value = if value in empty_values, do: nil, else: value

    put_change(changeset, field, value)
  end

  def add_base_error(struct, error) do
    struct
    |> change()
    |> add_error(:base, error)
  end

  def put_delete_if_set(changeset) do
    case get_change(changeset, :delete) do
      true -> %{changeset | action: :delete}
      _ -> changeset
    end
  end

  def put_ignore_unless_changed(changeset, fields \\ [])

  def put_ignore_unless_changed(%{valid?: true} = changeset, _fields) do
    changeset
  end

  def put_ignore_unless_changed(%{valid?: false, changes: changes} = changeset, []) do
    if changes == %{} do
      %{changeset | action: :ignore}
    else
      changeset
    end
  end

  def put_ignore_unless_changed(%{valid?: false} = changeset, fields) do
    if Enum.any?(fields, &changed?(changeset, &1)) do
      changeset
    else
      %{changeset | action: :ignore}
    end
  end

  def validate_email(changeset) do
    changeset
    |> validate_required([:email])
    |> validate_format(:email, ~r/^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/,
      message: "must have the @ sign and no spaces"
    )
    |> validate_length(:email, max: 160)
  end
end
