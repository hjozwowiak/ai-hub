defmodule AiHub.Storage do
  @moduledoc """
  Uploaded files (audio, images) wait on disk in one folder per job and are deleted when
  the job finishes. The folder is `:storage_dir` (env `AI_HUB_DATA_DIR` in production).
  """

  def root, do: Application.fetch_env!(:ai_hub, :storage_dir)

  def dir(job_id), do: Path.join(root(), job_id)

  @doc """
  Copies uploads (maps or `Plug.Upload` structs with `path`, `filename`, `content_type`)
  into the job's folder. Returns the file descriptions stored on the job.
  """
  def store(job_id, uploads) do
    dir = dir(job_id)
    File.mkdir_p!(dir)

    uploads
    |> Enum.with_index(1)
    |> Enum.map(fn {upload, n} ->
      filename = safe_name(upload.filename || "file")
      target = Path.join(dir, "#{n}-#{filename}")
      File.cp!(upload.path, target)

      %{
        "path" => target,
        "filename" => filename,
        "content_type" => upload.content_type || "application/octet-stream",
        "size" => File.stat!(target).size
      }
    end)
  end

  def delete(job_id) do
    File.rm_rf(dir(job_id))
    :ok
  end

  defp safe_name(name) do
    name
    |> Path.basename()
    |> String.replace(~r/[^\w.\-]+/u, "_")
    |> String.slice(0, 100)
  end
end
