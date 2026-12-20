defmodule AiHubWeb.HealthController do
  use AiHubWeb, :controller

  @doc """
  GET /api/health – whether the hub runs, which backends it uses and whether they
  answer, and how many jobs wait or run.
  """
  def show(conn, _params) do
    counts = AiHub.Jobs.counts()

    json(conn, %{
      status: "ok",
      backends: AiHub.Backends.health(),
      queue: %{queued: Map.get(counts, "queued", 0), running: Map.get(counts, "running", 0)}
    })
  end
end
