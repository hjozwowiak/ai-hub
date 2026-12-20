# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :ai_hub,
  ecto_repos: [AiHub.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Configure the endpoint
config :ai_hub, AiHubWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: AiHubWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: AiHub.PubSub,
  live_view: [signing_salt: "xFqRfJwU"]

# Which models answer. Fakes by default: no models run on the development laptop.
# runtime.exs switches to Ollama and whisper.cpp when AI_HUB_BACKEND=real.
config :ai_hub, AiHub.Backends,
  llm: AiHub.Backends.FakeLLM,
  transcriber: AiHub.Backends.FakeTranscriber

# Defaults for the real backends; runtime.exs overrides them from the environment.
config :ai_hub, AiHub.Backends.Ollama,
  url: "http://127.0.0.1:11434",
  text_model: "gemma3:12b",
  vision_model: "gemma3:12b",
  keep_alive: "30m",
  num_ctx: 8192,
  timeout_ms: 600_000

config :ai_hub, AiHub.Backends.WhisperCpp,
  url: "http://127.0.0.1:8080",
  model_name: "whisper large-v3-turbo",
  timeout_ms: 600_000

config :ai_hub, AiHub.Runner,
  job_timeout_ms: 900_000,
  keep_days: 7

config :ai_hub,
  env: config_env(),
  start_runner: true,
  token: nil,
  storage_dir: Path.expand("../tmp/uploads", __DIR__)

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
