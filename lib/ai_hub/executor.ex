defmodule AiHub.Executor do
  @moduledoc """
  Does the work of one job with the configured backends and returns
  `{:ok, result}` or `{:error, message}`.

  Results (string keys, stored as JSON):

    * transcribe: `%{"text", "model", "duration_ms"}`
    * generate / vision: `%{"text", "model", "duration_ms"}` plus `"json"` (the parsed
      answer) when the job has a schema

  With a schema, an answer that is not valid JSON or does not match the schema is asked
  for once more, with the problems listed, before the job fails.
  """

  alias AiHub.Backends
  alias AiHub.Jobs.Job

  @schema_attempts 2

  def run(%Job{} = job) do
    started = System.monotonic_time(:millisecond)

    outcome =
      try do
        do_run(job)
      rescue
        error -> {:error, "#{inspect(error.__struct__)}: #{Exception.message(error)}"}
      end

    case outcome do
      {:ok, result} ->
        {:ok, Map.put(result, "duration_ms", System.monotonic_time(:millisecond) - started)}

      {:error, message} ->
        {:error, message}
    end
  end

  defp do_run(%Job{kind: "transcribe", files: [file], input: input}) do
    with {:ok, %{text: text, model: model}} <-
           Backends.transcriber().transcribe(file, input["options"] || %{}) do
      {:ok, %{"text" => String.trim(text), "model" => model}}
    end
  end

  defp do_run(%Job{kind: kind, files: files, input: input}) when kind in ["generate", "vision"] do
    request = %{
      prompt: input["prompt"],
      system: input["system"],
      schema: input["schema"],
      images: Enum.map(files, & &1["path"]),
      options: input["options"] || %{}
    }

    generate(request, @schema_attempts)
  end

  defp generate(%{schema: nil} = request, _attempts) do
    with {:ok, %{text: text, model: model}} <- Backends.llm().generate(request) do
      {:ok, %{"text" => text, "model" => model}}
    end
  end

  defp generate(request, attempts) do
    with {:ok, %{text: text, model: model}} <- Backends.llm().generate(request) do
      case check(text, request.schema) do
        {:ok, json} ->
          {:ok, %{"text" => text, "json" => json, "model" => model}}

        {:error, problem} when attempts > 1 ->
          retry = %{
            request
            | prompt:
                request.prompt <>
                  "\n\nYour previous answer was rejected: #{problem}\n" <>
                  "Answer again with JSON only, matching the schema exactly."
          }

          generate(retry, attempts - 1)

        {:error, problem} ->
          {:error, "the model's answer did not match the schema: #{problem}"}
      end
    end
  end

  defp check(text, schema) do
    with {:ok, json} <- decode(text),
         :ok <- ExJsonSchema.Validator.validate(ExJsonSchema.Schema.resolve(schema), json) do
      {:ok, json}
    else
      {:error, errors} when is_list(errors) ->
        {:error, Enum.map_join(errors, "; ", fn {message, path} -> "#{path}: #{message}" end)}

      {:error, message} ->
        {:error, message}
    end
  end

  # Models sometimes wrap JSON in a Markdown code fence.
  defp decode(text) do
    cleaned =
      text
      |> String.trim()
      |> String.replace(~r/\A```(?:json)?\s*/, "")
      |> String.replace(~r/\s*```\z/, "")

    case Jason.decode(cleaned) do
      {:ok, json} -> {:ok, json}
      {:error, _} -> {:error, "the answer is not valid JSON"}
    end
  end
end
