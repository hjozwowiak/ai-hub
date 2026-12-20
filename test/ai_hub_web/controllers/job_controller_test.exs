defmodule AiHubWeb.JobControllerTest do
  use AiHubWeb.ConnCase, async: true

  import AiHub.Test.Files

  alias AiHub.Jobs

  @schema %{
    "type" => "object",
    "required" => ["title"],
    "properties" => %{"title" => %{"type" => "string", "examples" => ["Żurek"]}}
  }

  test "queues a JSON job, then shows its result", %{conn: conn} do
    conn =
      post(conn, ~p"/api/jobs", %{
        kind: "generate",
        prompt: "Przepis",
        schema: @schema,
        client: "masterchef"
      })

    assert %{"id" => id, "status" => "queued", "queue_position" => 1, "client" => "masterchef"} =
             json_response(conn, 202)

    Jobs.run_next()
    conn = get(build_conn(), ~p"/api/jobs/#{id}")

    assert %{
             "status" => "succeeded",
             "result" => %{"json" => %{"title" => "Żurek"}},
             "queue_position" => nil
           } =
             json_response(conn, 200)
  end

  test "takes images as multipart, with the schema as JSON text", %{conn: conn} do
    conn =
      post(conn, ~p"/api/jobs", %{
        "kind" => "vision",
        "prompt" => "Co jest na zdjęciach?",
        "schema" => Jason.encode!(@schema),
        "files" => [upload("a.jpg", "image/jpeg"), upload("b.png", "image/png")]
      })

    assert %{
             "files" => [
               %{"filename" => "a.jpg"},
               %{"filename" => "b.png", "content_type" => "image/png"}
             ]
           } =
             json_response(conn, 202)

    assert Jobs.run_next().result["json"] == %{"title" => "Żurek"}
  end

  test "takes a single recording as file", %{conn: conn} do
    conn =
      post(conn, ~p"/api/jobs", %{
        "kind" => "transcribe",
        "file" => upload("memo.webm", "audio/webm")
      })

    assert json_response(conn, 202)["kind"] == "transcribe"
    assert Jobs.run_next().result["text"] =~ "memo.webm"
  end

  test "answers 422 with field errors", %{conn: conn} do
    conn = post(conn, ~p"/api/jobs", %{kind: "vision", prompt: ""})

    assert %{
             "errors" => %{
               "prompt" => ["can't be blank"],
               "files" => ["must include at least one image"]
             }
           } =
             json_response(conn, 422)
  end

  test "cancels a waiting job, but not a finished one", %{conn: conn} do
    %{"id" => id} =
      conn |> post(~p"/api/jobs", %{kind: "generate", prompt: "Hi"}) |> json_response(202)

    assert %{"status" => "cancelled"} =
             build_conn() |> delete(~p"/api/jobs/#{id}") |> json_response(200)

    assert %{"error" => _} = build_conn() |> delete(~p"/api/jobs/#{id}") |> json_response(409)
  end

  test "answers 404 for unknown jobs", %{conn: conn} do
    assert json_response(get(conn, ~p"/api/jobs/#{Ecto.UUID.generate()}"), 404)
    assert json_response(get(build_conn(), ~p"/api/jobs/not-a-uuid"), 404)
  end

  test "posts the finished job to the callback URL", %{conn: conn} do
    test = self()

    Req.Test.stub(AiHub.Callbacks, fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:callback, conn.request_path, Jason.decode!(body)})
      Plug.Conn.send_resp(conn, 204, "")
    end)

    %{"id" => id} =
      conn
      |> post(~p"/api/jobs", %{
        kind: "generate",
        prompt: "Hi",
        callback_url: "http://localhost:4004/api/ai/done"
      })
      |> json_response(202)

    Jobs.run_next()

    assert_receive {:callback, "/api/ai/done",
                    %{"id" => ^id, "status" => "succeeded", "result" => %{"text" => _}}}
  end

  test "health shows the backends and the queue", %{conn: conn} do
    post(conn, ~p"/api/jobs", %{kind: "generate", prompt: "Hi"})

    assert %{
             "status" => "ok",
             "backends" => %{
               "llm" => %{"backend" => "fake"},
               "transcriber" => %{"backend" => "fake"}
             },
             "queue" => %{"queued" => 1, "running" => 0}
           } = build_conn() |> get(~p"/api/health") |> json_response(200)
  end
end
