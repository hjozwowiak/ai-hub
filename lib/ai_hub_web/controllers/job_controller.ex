defmodule AiHubWeb.JobController do
  use AiHubWeb, :controller

  alias AiHub.{Jobs, Runner}
  alias AiHubWeb.JobJSON

  @doc """
  POST /api/jobs – queues a job and answers 202 at once; poll GET /api/jobs/:id or pass
  a callback_url. Files come as multipart: `file` (one) or `files[]` (several).
  """
  def create(conn, params) do
    case Jobs.create_job(params, uploads(params)) do
      {:ok, job} ->
        Runner.notify()

        conn
        |> put_status(:accepted)
        |> json(JobJSON.data(job, Jobs.queue_position(job)))

      {:error, changeset} ->
        conn
        |> put_status(:unprocessable_entity)
        |> json(%{errors: errors(changeset)})
    end
  end

  def show(conn, %{"id" => id}) do
    case Jobs.get_job(id) do
      nil -> not_found(conn)
      job -> json(conn, JobJSON.data(job, Jobs.queue_position(job)))
    end
  end

  @doc "DELETE /api/jobs/:id – cancels a waiting or running job."
  def delete(conn, %{"id" => id}) do
    with job when not is_nil(job) <- Jobs.get_job(id),
         {:ok, cancelled} <- Runner.cancel(job) do
      json(conn, JobJSON.data(cancelled))
    else
      nil ->
        not_found(conn)

      {:error, :finished} ->
        conn |> put_status(:conflict) |> json(%{error: "the job has already finished"})
    end
  end

  defp uploads(params) do
    files =
      case params["files"] do
        list when is_list(list) -> list
        %{} = map -> Map.values(map)
        _ -> []
      end

    Enum.filter(List.wrap(params["file"]) ++ files, &match?(%Plug.Upload{}, &1))
  end

  defp errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  defp not_found(conn), do: conn |> put_status(:not_found) |> json(%{error: "job not found"})
end
