defmodule AiHubWeb.JobJSON do
  @moduledoc "The JSON shape of a job, for the API and for callbacks."

  alias AiHub.Jobs.Job

  def data(%Job{} = job, queue_position \\ nil) do
    %{
      id: job.id,
      kind: job.kind,
      status: job.status,
      client: job.client,
      queue_position: queue_position,
      files: Enum.map(job.files, &Map.take(&1, ["filename", "content_type", "size"])),
      result: job.result,
      error: job.error,
      created_at: job.inserted_at,
      started_at: job.started_at,
      finished_at: job.finished_at
    }
  end
end
