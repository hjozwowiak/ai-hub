defmodule AiHubWeb.Plugs.RequireToken do
  @moduledoc """
  When a token is configured (env `AI_HUB_TOKEN`), job requests must send it as
  `Authorization: Bearer <token>`. Without a token everyone on the network may use the
  hub, which is fine on a home network.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    case Application.get_env(:ai_hub, :token) do
      token when token in [nil, ""] ->
        conn

      token ->
        if Plug.Crypto.secure_compare(bearer(conn), token) do
          conn
        else
          conn
          |> put_resp_content_type("application/json")
          |> send_resp(401, Jason.encode!(%{error: "missing or wrong token"}))
          |> halt()
        end
    end
  end

  defp bearer(conn) do
    case get_req_header(conn, "authorization") do
      ["Bearer " <> token | _] -> String.trim(token)
      _ -> ""
    end
  end
end
