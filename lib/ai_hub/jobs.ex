defmodule AiHub.Jobs do
  @moduledoc """
  The job queue. Jobs run one at a time, oldest first (see `AiHub.Runner`): one machine
  with one GPU does one model call at a time, and a queue keeps memory predictable.
  """
  import Ecto.Changeset
  import Ecto.Query

  alias AiHub.{Callbacks, Executor, Repo, Storage}
  alias AiHub.Jobs.Job

  @max_files 10

  ## Creating

  @doc """
  Creates a queued job. `params` are the request fields (string keys): kind, client,
  prompt, system, schema (object or JSON text), options, callback_url. `uploads` are the
  sent files. Returns `{:ok, job}` or `{:error, changeset}`.
  """
  def create_job(params, uploads \\ []) do
    id = Ecto.UUID.generate()

    changeset =
      %Job{id: id}
      |> Job.create_changeset(%{
        "kind" => params["kind"],
        "client" => params["client"],
        "callback_url" => blank_to_nil(params["callback_url"]),
        "input" => input(params)
      })
      |> validate_input(params, uploads)

    if changeset.valid? do
      files = Storage.store(id, uploads)

      case changeset |> put_change(:files, files) |> Repo.insert() do
        {:ok, job} ->
          {:ok, job}

        {:error, changeset} ->
          Storage.delete(id)
          {:error, changeset}
      end
    else
      {:error, changeset}
    end
  end

  defp input(params) do
    %{
      "prompt" => blank_to_nil(params["prompt"]),
      "system" => blank_to_nil(params["system"]),
      "schema" => decode_json(params["schema"]),
      "options" => decode_json(params["options"]) || %{}
    }
    |> Map.reject(fn {_key, value} -> value in [nil, :invalid] end)
  end

  defp validate_input(changeset, params, uploads) do
    kind = get_field(changeset, :kind)
    prompt = blank_to_nil(params["prompt"])

    changeset
    |> validate_prompt(kind, prompt)
    |> validate_files(kind, uploads)
    |> validate_schema(params["schema"])
    |> validate_options(params["options"])
  end

  defp validate_prompt(changeset, kind, nil) when kind in ["generate", "vision"],
    do: add_error(changeset, :prompt, "can't be blank")

  defp validate_prompt(changeset, _kind, prompt)
       when is_binary(prompt) and byte_size(prompt) > 200_000,
       do: add_error(changeset, :prompt, "is too long")

  defp validate_prompt(changeset, _kind, _prompt), do: changeset

  defp validate_files(changeset, "transcribe", uploads) when length(uploads) != 1,
    do: add_error(changeset, :files, "must be exactly one audio file")

  defp validate_files(changeset, "vision", []),
    do: add_error(changeset, :files, "must include at least one image")

  defp validate_files(changeset, "vision", uploads) do
    cond do
      length(uploads) > @max_files ->
        add_error(changeset, :files, "can be at most #{@max_files} images")

      Enum.any?(uploads, &(not String.starts_with?(&1.content_type || "", "image/"))) ->
        add_error(changeset, :files, "must all be images")

      true ->
        changeset
    end
  end

  defp validate_files(changeset, "generate", [_ | _]),
    do: add_error(changeset, :files, "are not used by generate jobs (use vision for images)")

  defp validate_files(changeset, _kind, _uploads), do: changeset

  defp validate_schema(changeset, nil), do: changeset
  defp validate_schema(changeset, ""), do: changeset

  defp validate_schema(changeset, raw) do
    case decode_json(raw) do
      %{} = schema ->
        try do
          ExJsonSchema.Schema.resolve(schema)
          changeset
        rescue
          error ->
            add_error(
              changeset,
              :schema,
              "is not a valid JSON schema: #{Exception.message(error)}"
            )
        end

      _ ->
        add_error(changeset, :schema, "must be a JSON object")
    end
  end

  defp validate_options(changeset, nil), do: changeset
  defp validate_options(changeset, ""), do: changeset

  defp validate_options(changeset, raw) do
    if is_map(decode_json(raw)),
      do: changeset,
      else: add_error(changeset, :options, "must be a JSON object")
  end

  # Multipart requests send schema and options as JSON text; JSON requests as objects.
  defp decode_json(nil), do: nil
  defp decode_json(""), do: nil
  defp decode_json(%{} = map), do: map

  defp decode_json(text) when is_binary(text) do
    case Jason.decode(text) do
      {:ok, value} -> value
      {:error, _} -> :invalid
    end
  end

  defp decode_json(_other), do: :invalid

  defp blank_to_nil(value) when is_binary(value),
    do: if(String.trim(value) == "", do: nil, else: value)

  defp blank_to_nil(_value), do: nil

  ## Reading

  def get_job(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Job, uuid)
      :error -> nil
    end
  end

  @doc "1 for the next job to run, nil when the job is not waiting."
  def queue_position(%Job{status: "queued", inserted_at: inserted_at}) do
    Repo.aggregate(
      from(j in Job, where: j.status == "queued" and j.inserted_at <= ^inserted_at),
      :count
    )
  end

  def queue_position(_job), do: nil

  def counts do
    Job
    |> where([j], j.status in ["queued", "running"])
    |> group_by([j], j.status)
    |> select([j], {j.status, count(j.id)})
    |> Repo.all()
    |> Map.new()
  end

  ## Running

  @doc "Marks the oldest queued job as running and returns it, or nil."
  def claim_next do
    # A quiet check first: the runner asks every few seconds, mostly finding nothing.
    if Repo.exists?(where(Job, [j], j.status == "queued"), log: false), do: lock_next()
  end

  defp lock_next do
    Repo.transaction(fn ->
      Job
      |> where([j], j.status == "queued")
      |> order_by([j], asc: j.inserted_at)
      |> limit(1)
      |> lock("FOR UPDATE SKIP LOCKED")
      |> Repo.one()
      |> case do
        nil -> nil
        job -> job |> change(status: "running", started_at: now()) |> Repo.update!()
      end
    end)
    |> elem(1)
  end

  @doc """
  Stores the outcome of a running job, deletes its files and sends the callback.
  Does nothing when the job is no longer running (it was cancelled meanwhile).
  """
  def finish(%Job{id: id}, outcome) do
    {status, result, error} =
      case outcome do
        {:ok, result} -> {"succeeded", result, nil}
        {:error, message} -> {"failed", nil, message}
      end

    {count, jobs} =
      Job
      |> where([j], j.id == ^id and j.status == "running")
      |> select([j], j)
      |> Repo.update_all(
        set: [status: status, result: result, error: error, finished_at: now(), updated_at: now()]
      )

    Storage.delete(id)

    if count == 1 do
      job = hd(jobs)
      Callbacks.deliver(job)
      {:ok, job}
    else
      {:error, :not_running}
    end
  end

  @doc "Runs the next queued job in the calling process. Returns the finished job or nil."
  def run_next do
    case claim_next() do
      nil ->
        nil

      job ->
        case finish(job, Executor.run(job)) do
          {:ok, finished} -> finished
          {:error, :not_running} -> get_job(job.id)
        end
    end
  end

  @doc """
  Cancels a waiting job. A running job is stopped by `AiHub.Runner.cancel/1`, which then
  calls this. Finished jobs can't be cancelled.
  """
  def cancel(%Job{id: id}) do
    {count, jobs} =
      Job
      |> where([j], j.id == ^id and j.status in ["queued", "running"])
      |> select([j], j)
      |> Repo.update_all(
        set: [status: "cancelled", error: "cancelled", finished_at: now(), updated_at: now()]
      )

    Storage.delete(id)

    case jobs do
      [job] when count == 1 ->
        Callbacks.deliver(job)
        {:ok, job}

      _ ->
        {:error, :finished}
    end
  end

  @doc "After a crash or restart, jobs left running start again from the queue."
  def requeue_running do
    Job
    |> where([j], j.status == "running")
    |> Repo.update_all(set: [status: "queued", started_at: nil, updated_at: now()])
  end

  @doc "Deletes finished jobs older than `days` (clients poll results soon after)."
  def purge(days) do
    cutoff = DateTime.add(now(), -days * 86_400, :second)

    {count, ids} =
      Job
      |> where([j], j.status in ["succeeded", "failed", "cancelled"] and j.finished_at < ^cutoff)
      |> select([j], j.id)
      |> Repo.delete_all()

    Enum.each(ids || [], &Storage.delete/1)
    count
  end

  defp now, do: DateTime.utc_now()
end
