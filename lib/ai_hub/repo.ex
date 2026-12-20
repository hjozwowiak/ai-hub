defmodule AiHub.Repo do
  use Ecto.Repo,
    otp_app: :ai_hub,
    adapter: Ecto.Adapters.Postgres
end
