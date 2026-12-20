defmodule AiHub.Jobs.Job do
  @moduledoc """
  One piece of AI work: a transcription, a question about images (vision) or a text
  generation, optionally answered as JSON that matches a schema.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @timestamps_opts [type: :utc_datetime_usec]

  @kinds ~w(transcribe vision generate)
  @statuses ~w(queued running succeeded failed cancelled)

  schema "jobs" do
    field :kind, :string
    field :status, :string, default: "queued"
    field :client, :string
    field :input, :map, default: %{}
    field :files, {:array, :map}, default: []
    field :result, :map
    field :error, :string
    field :callback_url, :string
    field :started_at, :utc_datetime_usec
    field :finished_at, :utc_datetime_usec

    timestamps()
  end

  def kinds, do: @kinds
  def statuses, do: @statuses

  def finished?(%__MODULE__{status: status}), do: status in ~w(succeeded failed cancelled)

  @doc "A new job from client parameters (files are attached separately)."
  def create_changeset(job \\ %__MODULE__{}, attrs) do
    job
    |> cast(attrs, [:kind, :client, :input, :callback_url])
    |> validate_required([:kind])
    |> validate_inclusion(:kind, @kinds, message: "must be one of: #{Enum.join(@kinds, ", ")}")
    |> validate_length(:client, max: 50)
    |> validate_length(:callback_url, max: 500)
    |> validate_change(:callback_url, fn :callback_url, url ->
      case URI.parse(url) do
        %URI{scheme: scheme, host: host} when scheme in ["http", "https"] and is_binary(host) ->
          []

        _ ->
          [callback_url: "must be an http(s) URL"]
      end
    end)
  end
end
