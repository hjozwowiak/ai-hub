defmodule AiHub.ExecutorTest do
  # Swaps the configured model, so not async.
  use AiHub.DataCase, async: false

  alias AiHub.{Jobs, Test.ScriptedLLM}

  @schema %{
    "type" => "object",
    "required" => ["title"],
    "properties" => %{"title" => %{"type" => "string"}}
  }

  setup do
    original = Application.fetch_env!(:ai_hub, AiHub.Backends)
    Application.put_env(:ai_hub, AiHub.Backends, Keyword.put(original, :llm, ScriptedLLM))
    on_exit(fn -> Application.put_env(:ai_hub, AiHub.Backends, original) end)
  end

  defp run(answers, params) do
    ScriptedLLM.start(answers)
    {:ok, _} = Jobs.create_job(Map.merge(%{"kind" => "generate", "prompt" => "Przepis"}, params))
    Jobs.run_next()
  end

  test "asks again when the answer does not match the schema, listing the problems" do
    job = run([{:ok, ~s({"name": "x"})}, {:ok, ~s({"title": "Bigos"})}], %{"schema" => @schema})

    assert job.status == "succeeded"
    assert job.result["json"] == %{"title" => "Bigos"}
    assert [_, retry] = ScriptedLLM.requests()
    assert retry.prompt =~ "Your previous answer was rejected"
    assert retry.prompt =~ "title"
  end

  test "fails after the second wrong answer" do
    job = run([{:ok, "no json here"}, {:ok, "[]"}], %{"schema" => @schema})

    assert job.status == "failed"
    assert job.error =~ "did not match the schema"
  end

  test "accepts JSON wrapped in a Markdown code fence" do
    job = run([{:ok, "```json\n{\"title\": \"Bigos\"}\n```"}], %{"schema" => @schema})

    assert job.result["json"] == %{"title" => "Bigos"}
  end

  test "passes backend errors on" do
    job = run([{:error, "Ollama is not reachable"}], %{})

    assert job.status == "failed"
    assert job.error == "Ollama is not reachable"
  end

  test "keeps free text as it is when there is no schema" do
    job = run([{:ok, "Dodaj sól."}], %{"system" => "Jesteś kucharzem."})

    assert job.result["text"] == "Dodaj sól."
    assert [%{system: "Jesteś kucharzem.", schema: nil, images: []}] = ScriptedLLM.requests()
  end
end
