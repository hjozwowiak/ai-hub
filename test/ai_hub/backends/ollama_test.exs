defmodule AiHub.Backends.OllamaTest do
  use ExUnit.Case, async: true

  alias AiHub.Backends.Ollama

  defp request(overrides \\ %{}) do
    Map.merge(
      %{prompt: "Przepis?", system: nil, schema: nil, images: [], options: %{}},
      overrides
    )
  end

  defp read_json(conn) do
    {:ok, body, conn} = Plug.Conn.read_body(conn)
    {Jason.decode!(body), conn}
  end

  defp answer(conn, content),
    do:
      Req.Test.json(conn, %{
        "message" => %{"role" => "assistant", "content" => content},
        "done" => true
      })

  test "sends a non-streamed chat request with the text model and default options" do
    Req.Test.stub(Ollama, fn conn ->
      {body, conn} = read_json(conn)

      assert conn.method == "POST"
      assert conn.request_path == "/api/chat"
      assert body["model"] == "gemma3:12b"
      assert body["stream"] == false
      assert body["keep_alive"] == "30m"
      assert body["options"] == %{"temperature" => 0, "num_ctx" => 8192}
      assert body["messages"] == [%{"role" => "user", "content" => "Przepis?"}]
      refute Map.has_key?(body, "format")

      answer(conn, "Oto przepis.")
    end)

    assert {:ok, %{text: "Oto przepis.", model: "gemma3:12b"}} = Ollama.generate(request())
  end

  test "sends the system message, the schema as format, images as base64 and allowed client options" do
    path = Path.join(System.tmp_dir!(), "ollama_test_#{System.unique_integer([:positive])}.jpg")
    File.write!(path, <<255, 216, 255>>)
    schema = %{"type" => "object", "properties" => %{"title" => %{"type" => "string"}}}

    Req.Test.stub(Ollama, fn conn ->
      {body, conn} = read_json(conn)

      assert [
               %{"role" => "system", "content" => "Kucharz"},
               %{"role" => "user", "images" => [image]}
             ] = body["messages"]

      assert image == Base.encode64(<<255, 216, 255>>)
      assert body["format"] == schema
      assert body["options"] == %{"temperature" => 0.4, "num_ctx" => 8192}

      answer(conn, ~s({"title": "Bigos"}))
    end)

    assert {:ok, %{text: ~s({"title": "Bigos"})}} =
             Ollama.generate(
               request(%{
                 system: "Kucharz",
                 schema: schema,
                 images: [path],
                 options: %{"temperature" => 0.4, "rm_rf" => true}
               })
             )
  end

  test "reports Ollama's error message" do
    Req.Test.stub(Ollama, fn conn ->
      conn
      |> Plug.Conn.put_status(404)
      |> Req.Test.json(%{"error" => "model 'gemma3:12b' not found"})
    end)

    assert {:error, "Ollama answered 404: model 'gemma3:12b' not found"} =
             Ollama.generate(request())
  end

  test "reports when Ollama does not answer" do
    Req.Test.stub(Ollama, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, message} = Ollama.generate(request())
    assert message =~ "Ollama is not reachable at http://127.0.0.1:11434"
  end

  test "health shows the version and models that are not pulled yet" do
    Req.Test.stub(Ollama, fn conn ->
      case conn.request_path do
        "/api/version" ->
          Req.Test.json(conn, %{"version" => "0.9.0"})

        "/api/tags" ->
          Req.Test.json(conn, %{
            "models" => [%{"name" => "llama3.2:latest", "model" => "llama3.2:latest"}]
          })
      end
    end)

    assert %{
             "status" => "models missing",
             "version" => "0.9.0",
             "missing_models" => ["gemma3:12b"]
           } = Ollama.health()
  end

  test "health is unreachable when Ollama does not answer" do
    Req.Test.stub(Ollama, &Req.Test.transport_error(&1, :econnrefused))

    assert %{"status" => "unreachable"} = Ollama.health()
  end
end
