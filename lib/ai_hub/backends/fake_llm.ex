defmodule AiHub.Backends.FakeLLM do
  @moduledoc """
  Answers without a model, for development and tests on machines without AI.

    * With a schema: JSON built from the schema by `AiHub.SchemaSample`.
    * Without: a short text that repeats the start of the prompt.

  `config :ai_hub, AiHub.Backends.FakeLLM, delay_ms: 1500` makes it slow like a real
  model, so clients can show their waiting state.
  """
  @behaviour AiHub.Backends.LLM

  @impl true
  def generate(request) do
    delay()

    text =
      case request.schema do
        nil ->
          images = if request.images == [], do: "", else: " (#{length(request.images)} image(s))"
          "Fake answer#{images} to: " <> String.slice(request.prompt, 0, 80)

        schema ->
          Jason.encode!(AiHub.SchemaSample.build(schema))
      end

    {:ok, %{text: text, model: "fake"}}
  end

  @impl true
  def health, do: %{"backend" => "fake", "status" => "ok"}

  defp delay do
    case Application.get_env(:ai_hub, __MODULE__, [])[:delay_ms] do
      ms when is_integer(ms) and ms > 0 -> Process.sleep(ms)
      _ -> :ok
    end
  end
end
