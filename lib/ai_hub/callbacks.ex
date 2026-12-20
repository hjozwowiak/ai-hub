defmodule AiHub.Callbacks do
  @moduledoc """
  When a job with a `callback_url` finishes, POSTs the job (the same JSON as
  `GET /api/jobs/:id`) to that URL. Retried a few times; a callback that never arrives
  does not change the job, since clients can always poll.
  """
  require Logger

  alias AiHub.Jobs.Job

  def deliver(%Job{callback_url: nil}), do: :ok

  def deliver(%Job{} = job) do
    if config(:sync) do
      post(job)
    else
      Task.Supervisor.start_child(AiHub.TaskSupervisor, fn -> post(job) end)
    end

    :ok
  end

  defp post(job) do
    options =
      [
        json: AiHubWeb.JobJSON.data(job),
        receive_timeout: 10_000,
        retry: :transient,
        max_retries: 3
      ]
      |> Keyword.merge(config(:req_options) || [])

    case Req.post(job.callback_url, options) do
      {:ok, %Req.Response{status: status}} when status in 200..299 ->
        :ok

      {:ok, %Req.Response{status: status}} ->
        Logger.warning("Callback for job #{job.id} to #{job.callback_url} answered #{status}")

      {:error, exception} ->
        Logger.warning(
          "Callback for job #{job.id} to #{job.callback_url} failed: #{Exception.message(exception)}"
        )
    end
  end

  defp config(key), do: Application.get_env(:ai_hub, __MODULE__, [])[key]
end
