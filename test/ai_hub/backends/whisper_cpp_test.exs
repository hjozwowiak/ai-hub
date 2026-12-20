defmodule AiHub.Backends.WhisperCppTest do
  use ExUnit.Case, async: true

  alias AiHub.Backends.WhisperCpp

  @parsers Plug.Parsers.init(parsers: [:multipart], pass: ["*/*"])

  setup do
    path = Path.join(System.tmp_dir!(), "whisper_test_#{System.unique_integer([:positive])}.m4a")
    File.write!(path, "audio bytes")

    %{
      recording: %{
        "path" => path,
        "filename" => "memo.m4a",
        "content_type" => "audio/mp4",
        "size" => 11
      }
    }
  end

  test "posts the recording as multipart to /inference and reads the text", %{recording: file} do
    Req.Test.stub(WhisperCpp, fn conn ->
      conn = Plug.Parsers.call(conn, @parsers)

      assert conn.method == "POST"
      assert conn.request_path == "/inference"

      assert %Plug.Upload{filename: "memo.m4a", content_type: "audio/mp4", path: upload} =
               conn.body_params["file"]

      assert File.read!(upload) == "audio bytes"
      assert conn.body_params["response_format"] == "json"
      assert conn.body_params["temperature"] == "0.0"
      assert conn.body_params["prompt"] == "mąka, żurek"

      Req.Test.json(conn, %{"text" => " Weź dwie szklanki mąki.\n"})
    end)

    assert {:ok, %{text: "Weź dwie szklanki mąki.", model: "whisper large-v3-turbo"}} =
             WhisperCpp.transcribe(file, %{"prompt" => "mąka, żurek"})
  end

  test "reads a plain-text answer too", %{recording: file} do
    Req.Test.stub(WhisperCpp, &Plug.Conn.send_resp(&1, 200, " Dwa jajka. "))

    assert {:ok, %{text: "Dwa jajka."}} = WhisperCpp.transcribe(file, %{})
  end

  test "reports errors from the server", %{recording: file} do
    Req.Test.stub(WhisperCpp, fn conn ->
      conn |> Plug.Conn.put_status(500) |> Req.Test.json(%{"error" => "failed to read audio"})
    end)

    assert {:error, "whisper-server answered 500: failed to read audio"} =
             WhisperCpp.transcribe(file, %{})
  end

  test "reports when the server does not answer", %{recording: file} do
    Req.Test.stub(WhisperCpp, &Req.Test.transport_error(&1, :econnrefused))

    assert {:error, message} = WhisperCpp.transcribe(file, %{})
    assert message =~ "not reachable at http://127.0.0.1:8080"
    assert %{"status" => "unreachable"} = WhisperCpp.health()
  end

  test "health is ok when the server answers" do
    Req.Test.stub(WhisperCpp, &Plug.Conn.send_resp(&1, 200, "<html></html>"))

    assert %{"status" => "ok", "model" => "whisper large-v3-turbo"} = WhisperCpp.health()
  end
end
