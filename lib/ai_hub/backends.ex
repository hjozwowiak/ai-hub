defmodule AiHub.Backends do
  @moduledoc """
  The configured model backends. Development and tests use fakes (no models on the
  laptop); the AI machine sets `AI_HUB_BACKEND=real` to use Ollama and whisper.cpp.
  """

  def llm, do: Keyword.fetch!(config(), :llm)
  def transcriber, do: Keyword.fetch!(config(), :transcriber)

  def health do
    %{"llm" => llm().health(), "transcriber" => transcriber().health()}
  end

  defp config, do: Application.fetch_env!(:ai_hub, __MODULE__)
end
