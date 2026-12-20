defmodule AiHub.Release do
  @moduledoc """
  Tasks for a release, where Mix is not available:

      bin/ai_hub eval "AiHub.Release.migrate()"
  """
  @app :ai_hub

  def migrate do
    Application.ensure_all_started(:ssl)
    Application.load(@app)

    for repo <- Application.fetch_env!(@app, :ecto_repos) do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end
end
