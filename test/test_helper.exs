Mox.defmock(Harbor.CheckoutCallbacksMock, for: Harbor.Checkout.Callbacks)
Application.put_env(:harbor, :checkout_callbacks, Harbor.CheckoutCallbacksMock)
Mox.defmock(Harbor.Tax.TaxProviderMock, for: Harbor.Tax.TaxProvider)
Application.put_env(:harbor, :tax_provider, Harbor.Tax.TaxProviderMock)

Mox.defmock(Harbor.Billing.PaymentProviderMock, for: Harbor.Billing.PaymentProvider)
Application.put_env(:harbor, :payment_provider, Harbor.Billing.PaymentProviderMock)

Mox.defmock(Harbor.NotifierMock, for: Harbor.Notifier)
Application.put_env(:harbor, :notifier, Harbor.NotifierMock)

{:ok, supervisor} =
  Supervisor.start_link(
    [
      {Phoenix.PubSub, name: Harbor.Web.TestPubSub},
      Harbor.Web.Telemetry,
      Harbor.TestRepo
    ],
    strategy: :one_for_one
  )

Ecto.Adapters.Postgres.storage_up(Harbor.TestRepo.config())
Ecto.Migrator.up(Harbor.TestRepo, 1, Harbor.Migration)
Ecto.Migrator.up(Harbor.TestRepo, 2, Oban.Migration)
{:ok, _} = Supervisor.start_child(supervisor, Harbor.TestOban)
Harbor.Seeds.run()

{:ok, _} = Harbor.Web.TestEndpoint.start_link()

# Not matching here, since it may or may not be started depending on how tests
# are run. (mix precommit vs. mix test)
Application.ensure_all_started(:credo)

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(Harbor.TestRepo, :manual)
