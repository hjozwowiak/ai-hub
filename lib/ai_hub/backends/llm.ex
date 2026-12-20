defmodule AiHub.Backends.LLM do
  @moduledoc """
  A language model, optionally with vision.

  The request:

    * `:prompt` – the user message
    * `:system` – the system message, or nil
    * `:schema` – a JSON schema the answer must match, or nil for free text
    * `:images` – paths of images to look at (vision jobs), or `[]`
    * `:options` – model options from the client, e.g. `%{"temperature" => 0.2}`
  """

  @type request :: %{
          prompt: String.t(),
          system: String.t() | nil,
          schema: map() | nil,
          images: [String.t()],
          options: map()
        }

  @callback generate(request()) ::
              {:ok, %{text: String.t(), model: String.t()}} | {:error, String.t()}

  @doc "What the health endpoint shows about this backend."
  @callback health() :: map()
end
