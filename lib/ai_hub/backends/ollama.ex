defmodule AiHub.Backends.Ollama do
  @moduledoc """
  Language and vision models served by Ollama (`POST /api/chat`, not streamed).

  Configuration (`config :ai_hub, AiHub.Backends.Ollama`, set from env in runtime.exs):

    * `:url` – e.g. `http://127.0.0.1:11434`
    * `:text_model` – used for generate jobs
    * `:vision_model` – used for jobs with images (may be the same model)
    * `:keep_alive` – how long Ollama keeps a model in memory after a call, e.g. "30m"
    * `:num_ctx` – context length in tokens (Ollama's default is small for long recipes)
    * `:timeout_ms` – how long one call may take
    * `:req_options` – extra `Req` options (tests use a `Req.Test` stub)

  A schema goes to Ollama's `format`, which constrains the answer to that JSON schema.
  """
  @behaviour AiHub.Backends.LLM

  # Model options a client may set; anything else is ignored.
  @client_options ~w(temperature top_p top_k seed num_predict num_ctx)

  @impl true
  def generate(request) do
    model = if request.images == [], do: config(:text_model), else: config(:vision_model)

    body =
      %{
        "model" => model,
        "messages" => messages(request),
        "stream" => false,
        "keep_alive" => config(:keep_alive),
        "options" => options(request.options)
      }
      |> put_format(request.schema)

    case Req.post(req(), url: "/api/chat", json: body) do
      {:ok, %Req.Response{status: 200, body: %{"message" => %{"content" => content}}}} ->
        {:ok, %{text: content, model: model}}

      {:ok, %Req.Response{status: status, body: body}} ->
        {:error, "Ollama answered #{status}: #{error_text(body)}"}

      {:error, exception} ->
        {:error, "Ollama is not reachable at #{config(:url)}: #{Exception.message(exception)}"}
    end
  end

  @impl true
  def health do
    base = %{
      "backend" => "ollama",
      "url" => config(:url),
      "text_model" => config(:text_model),
      "vision_model" => config(:vision_model)
    }

    with {:ok, %Req.Response{status: 200, body: %{"version" => version}}} <-
           Req.get(req(receive_timeout: 3_000), url: "/api/version"),
         {:ok, %Req.Response{status: 200, body: %{"models" => models}}} <-
           Req.get(req(receive_timeout: 3_000), url: "/api/tags") do
      installed = Enum.flat_map(models, &[&1["name"], &1["model"]])

      missing =
        Enum.uniq(
          for m <- [config(:text_model), config(:vision_model)],
              not installed?(m, installed),
              do: m
        )

      Map.merge(base, %{
        "status" => if(missing == [], do: "ok", else: "models missing"),
        "version" => version,
        "missing_models" => missing
      })
    else
      _ -> Map.put(base, "status", "unreachable")
    end
  end

  # "qwen2.5vl:7b" matches itself; a name without a tag matches "<name>:latest".
  defp installed?(model, installed) do
    model in installed or (not String.contains?(model, ":") and "#{model}:latest" in installed)
  end

  defp messages(request) do
    system = if request.system, do: [%{"role" => "system", "content" => request.system}], else: []

    user =
      case request.images do
        [] ->
          %{"role" => "user", "content" => request.prompt}

        paths ->
          %{
            "role" => "user",
            "content" => request.prompt,
            "images" => Enum.map(paths, &encode_image/1)
          }
      end

    system ++ [user]
  end

  defp encode_image(path), do: path |> File.read!() |> Base.encode64()

  defp options(client_options) do
    defaults = %{"temperature" => 0}

    defaults =
      if config(:num_ctx), do: Map.put(defaults, "num_ctx", config(:num_ctx)), else: defaults

    Map.merge(defaults, Map.take(client_options || %{}, @client_options))
  end

  defp put_format(body, nil), do: body
  defp put_format(body, schema), do: Map.put(body, "format", schema)

  defp error_text(%{"error" => error}), do: to_string(error)
  defp error_text(body) when is_binary(body), do: String.slice(body, 0, 300)
  defp error_text(body), do: inspect(body, limit: 20)

  defp req(overrides \\ []) do
    [base_url: config(:url), receive_timeout: config(:timeout_ms), retry: false]
    |> Keyword.merge(overrides)
    |> Req.new()
    |> Req.merge(config(:req_options) || [])
  end

  defp config(key), do: Application.get_env(:ai_hub, __MODULE__, [])[key]
end
