import Config

# No forced HTTPS: the hub is called over plain HTTP by the other apps on the home
# network (e.g. http://<ai-machine>:4010). Phoenix's default force_ssl would redirect
# those calls to port 443, where nothing listens.

# Do not print debug messages in production
config :logger, level: :info

# Runtime production configuration, including reading
# of environment variables, is done on config/runtime.exs.
