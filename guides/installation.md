# Installation

Harbor requires [Oban](https://hexdocs.pm/oban) for background job processing.
Follow Oban's [installation guide](https://hexdocs.pm/oban/installation.html)
before proceeding.

## Add the dependency

Add `:harbor` to your list of dependencies in `mix.exs`:

```elixir
def deps do
  [
    {:harbor, "~> 0.1"}
  ]
end
```

## Configure infrastructure

Harbor uses proxy modules for Repo, Oban, and Mailer so it can delegate to your
app's own implementations. Point each one at the corresponding module in your app:

```elixir
# config/config.exs
config :harbor, :repo, MyApp.Repo
config :harbor, :oban, MyApp.Oban
config :harbor, :mailer, MyApp.Mailer
```

Your Oban instance should include at least the `media_uploads` and `billing`
queues:

```elixir
config :my_app, MyApp.Oban,
  queues: [media_uploads: 10, billing: 10],
  # ...
```

## Configure the email sender

Set the sender used by Harbor's authentication emails in your runtime configuration:

```elixir
# config/runtime.exs
config :harbor, :email_from, {"My Store", "support@example.com"}
```

Use `Harbor.Config.email_from/0` in your own email builders to share this sender.

## Configure money

Harbor uses [ex_money](https://hexdocs.pm/ex_money) for monetary values. Configure
Money's exchange rate service and Postgrex's JSON library:

```elixir
# config/config.exs
config :ex_money,
  auto_start_exchange_rate_service: false,
  exchange_rates_retrieve_every: :never

config :postgrex, :json_library, JSON
```

## Configure providers

Harbor requires an S3 bucket and CDN URL for media storage:

```elixir
# config/config.exs
config :harbor, :s3_bucket, "my-bucket"
config :harbor, :cdn_url, "https://my-distribution.cloudfront.net"
```

## Run migrations

Harbor tables use the `harbor` schema by default. To use a different schema,
set the prefix before compiling Harbor:

```elixir
# config/config.exs
config :harbor, :schema_prefix, "commerce"
```

Generate a migration for Harbor's tables:

```bash
mix ecto.gen.migration add_harbor
```

```elixir
defmodule MyApp.Repo.Migrations.AddHarbor do
  use Ecto.Migration

  def up, do: Harbor.Migration.up()
  def down, do: Harbor.Migration.down()
end
```

Then run:

```bash
mix ecto.migrate
```

## Mount routes

Import `Harbor.Web.Router` and `Harbor.Web.UserAuth` in your router, add the
required plugs to your browser pipeline, and mount Harbor's route groups:

```elixir
defmodule MyAppWeb.Router do
  use Phoenix.Router

  import Plug.Conn
  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Harbor.Web.UserAuth
  import Harbor.Web.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {Harbor.Web.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  scope "/" do
    pipe_through :browser

    harbor_storefront()
    harbor_authenticated()
    harbor_admin()
  end
end
```

`harbor_admin/0` mounts under `/admin` by default. Pass a custom path to change
it:

```elixir
harbor_admin("/manage")
```

## Start supervision

Add Harbor's telemetry worker to your application's supervision tree:

```elixir
# lib/my_app/application.ex
children = [
  MyApp.Repo,
  Harbor.Web.Telemetry,
  MyAppWeb.Endpoint
]
```

### Checkout tax address policy

By default, tax preparation uses the shipping address saved on the order when
the customer completes the shipping step. Later address book edits or deletions
do not change this snapshot. For orders without one, configure a host callback module:

```elixir
defmodule MyApp.CheckoutCallbacks do
  use Harbor.Checkout.Callbacks

  @impl true
  def tax_address(scope, session) do
    super(scope, session) || %{country: "US", region: "CA", postal_code: "94103"}
  end
end

config :harbor, :checkout_callbacks, MyApp.CheckoutCallbacks
```

The callback receives the actual caller scope and preloaded session outside write
transactions. `super/2` preserves shipping-address precedence; an override may
instead choose a different address based on scope/session. Return an atom-keyed
map with `country` and optional `region`/`postal_code`, or `nil` if no address is
available. Returning `nil` prevents tax preparation and blocks submission when
tax is enabled. The callback does not change the customer's shipping address.
