defmodule AiHub.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application
  require Logger

  @impl true
  def start(_type, _args) do
    children = [
      AiHubWeb.Telemetry,
      AiHub.Repo,
      {DNSCluster, query: Application.get_env(:ai_hub, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: AiHub.PubSub},
      # Model calls and callbacks run in tasks under this supervisor.
      {Task.Supervisor, name: AiHub.TaskSupervisor}
    ]

    # Tests run jobs themselves (AiHub.Jobs.run_next/0) or start the runner when needed.
    runner = if Application.get_env(:ai_hub, :start_runner, true), do: [AiHub.Runner], else: []

    children = children ++ runner ++ [AiHubWeb.Endpoint]

    # A forgotten AI_HUB_BACKEND=real on the AI machine would otherwise go unnoticed:
    # apps would get fake answers that look valid.
    if Application.get_env(:ai_hub, :env) == :prod and
         AiHub.Backends.llm() == AiHub.Backends.FakeLLM do
      Logger.warning("AI Hub runs with FAKE backends. Set AI_HUB_BACKEND=real to use the models.")
    end

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: AiHub.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    AiHubWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
