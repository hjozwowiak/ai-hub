defmodule AiHubWeb.Plugs.RequireTokenTest do
  # Sets a global token, so not async.
  use AiHubWeb.ConnCase, async: false

  setup do
    Application.put_env(:ai_hub, :token, "s3cret")
    on_exit(fn -> Application.put_env(:ai_hub, :token, nil) end)
  end

  test "rejects job requests without the right token", %{conn: conn} do
    assert %{"error" => "missing or wrong token"} =
             conn |> get(~p"/api/jobs/#{Ecto.UUID.generate()}") |> json_response(401)

    conn =
      build_conn()
      |> put_req_header("authorization", "Bearer wrong")
      |> get(~p"/api/jobs/#{Ecto.UUID.generate()}")

    assert json_response(conn, 401)
  end

  test "accepts the right token", %{conn: conn} do
    conn =
      conn
      |> put_req_header("authorization", "Bearer s3cret")
      |> get(~p"/api/jobs/#{Ecto.UUID.generate()}")

    assert json_response(conn, 404)
  end

  test "leaves the health check open", %{conn: conn} do
    assert json_response(get(conn, ~p"/api/health"), 200)
  end
end
