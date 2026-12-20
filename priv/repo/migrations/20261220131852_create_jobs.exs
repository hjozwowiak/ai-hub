defmodule AiHub.Repo.Migrations.CreateJobs do
  use Ecto.Migration

  def change do
    create table(:jobs, primary_key: false) do
      add :id, :binary_id, primary_key: true
      # transcribe | vision | generate
      add :kind, :string, null: false
      # queued | running | succeeded | failed | cancelled
      add :status, :string, null: false, default: "queued"
      # Which app asked (e.g. "masterchef"); for logs and the health page only.
      add :client, :string
      # prompt, system, schema, options
      add :input, :map, null: false, default: %{}

      # Uploaded files kept on disk until the job finishes: [%{path, filename, content_type, size}]
      add :files, {:array, :map}, null: false, default: []
      add :result, :map
      add :error, :text
      add :callback_url, :string
      add :started_at, :utc_datetime_usec
      add :finished_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create index(:jobs, [:status, :inserted_at])
    create index(:jobs, [:finished_at])
  end
end
