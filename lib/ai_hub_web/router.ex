defmodule AiHubWeb.Router do
  use AiHubWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :token do
    plug AiHubWeb.Plugs.RequireToken
  end

  scope "/api", AiHubWeb do
    pipe_through :api

    get "/health", HealthController, :show
  end

  scope "/api", AiHubWeb do
    pipe_through [:api, :token]

    resources "/jobs", JobController, only: [:create, :show, :delete]
  end
end
