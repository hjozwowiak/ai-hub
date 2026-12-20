defmodule AiHub.Backends.FakeTranscriber do
  @moduledoc """
  "Transcribes" without a model: returns a fixed Polish text that names the file, for
  development and tests on machines without AI. `delay_ms` works like in
  `AiHub.Backends.FakeLLM`.
  """
  @behaviour AiHub.Backends.Transcriber

  @impl true
  def transcribe(file, _options) do
    case Application.get_env(:ai_hub, __MODULE__, [])[:delay_ms] do
      ms when is_integer(ms) and ms > 0 -> Process.sleep(ms)
      _ -> :ok
    end

    kb = div(file["size"] || 0, 1024)

    {:ok,
     %{
       text:
         "To jest testowa transkrypcja pliku #{file["filename"]} (#{kb} KB). " <>
           "Weź dwie szklanki mąki, jedno jajko i szczyptę soli. Wymieszaj i odstaw na pół godziny.",
       model: "fake"
     }}
  end

  @impl true
  def health, do: %{"backend" => "fake", "status" => "ok"}
end
