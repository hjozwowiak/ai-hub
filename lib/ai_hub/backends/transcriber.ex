defmodule AiHub.Backends.Transcriber do
  @moduledoc """
  Speech to text. The file is a stored job file (`"path"`, `"filename"`,
  `"content_type"`, `"size"`); options come from the client.
  """

  @callback transcribe(file :: map(), options :: map()) ::
              {:ok, %{text: String.t(), model: String.t()}} | {:error, String.t()}

  @callback health() :: map()
end
