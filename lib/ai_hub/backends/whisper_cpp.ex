defmodule AiHub.Backends.WhisperCpp do
  @moduledoc """
  Speech to text with whisper.cpp's HTTP server (`whisper-server`, `POST /inference`).

  The server is started with the model and language (`-m ... -l pl`) and with
  `--convert`, so it accepts phone recordings (m4a, mp3, webm, ogg) by converting them
  with ffmpeg. See README.md, "Deployment".

  Configuration (`config :ai_hub, AiHub.Backends.WhisperCpp`):

    * `:url` – e.g. `http://127.0.0.1:8080`
    * `:model_name` – shown in results, e.g. "whisper large-v3-turbo"
    * `:timeout_ms` – how long one transcription may take
    * `:req_options` – extra `Req` options (tests use a `Req.Test` stub)

  A client option `"prompt"` passes words to expect (e.g. ingredient names) to the model.
  """
  @behaviour AiHub.Backends.Transcriber

  @impl true
  def transcribe(file, options) do
    form =
      [
        file:
          {File.read!(file["path"]),
           filename: file["filename"], content_type: file["content_type"]},
        temperature: "0.0",
        response_format: "json"
      ] ++ prompt(options)

    case Req.post(req(), url: "/inference", form_multipart: form) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        case text(body) do
          {:ok, text} -> {:ok, %{text: text, model: config(:model_name) || "whisper.cpp"}}
          {:error, message} -> {:error, "whisper-server: #{message}"}
        end

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, "whisper-server answered #{status}: #{body |> text() |> elem(1)}"}

      {:error, exception} ->
        {:error,
         "whisper-server is not reachable at #{config(:url)}: #{Exception.message(exception)}"}
    end
  end

  @impl true
  def health do
    base = %{"backend" => "whisper.cpp", "url" => config(:url), "model" => config(:model_name)}

    # The server documents no health endpoint; any HTTP answer means it is up.
    case Req.get(req(receive_timeout: 3_000), url: "/") do
      {:ok, %Req.Response{}} -> Map.put(base, "status", "ok")
      {:error, _} -> Map.put(base, "status", "unreachable")
    end
  end

  defp prompt(%{"prompt" => prompt}) when is_binary(prompt) and prompt != "", do: [prompt: prompt]
  defp prompt(_options), do: []

  # The answer is JSON with "text" (or "error"); read plain text too, to be safe.
  defp text(%{"text" => text}) when is_binary(text), do: {:ok, String.trim(text)}
  defp text(%{"error" => error}), do: {:error, to_string(error)}

  defp text(body) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = json} -> text(json)
      _ -> {:ok, String.trim(body)}
    end
  end

  defp text(body), do: {:error, "unexpected answer: #{inspect(body, limit: 20)}"}

  defp req(overrides \\ []) do
    [base_url: config(:url), receive_timeout: config(:timeout_ms), retry: false]
    |> Keyword.merge(overrides)
    |> Req.new()
    |> Req.merge(config(:req_options) || [])
  end

  defp config(key), do: Application.get_env(:ai_hub, __MODULE__, [])[key]
end
