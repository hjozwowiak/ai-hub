defmodule AiHub.Test.Files do
  @moduledoc "Small files for upload tests."

  @doc "Writes `content` to a temporary file and returns it as an upload."
  def upload(filename, content_type, content \\ "data") do
    dir = Path.join(System.tmp_dir!(), "ai_hub_test_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    path = Path.join(dir, filename)
    File.write!(path, content)
    %Plug.Upload{path: path, filename: filename, content_type: content_type}
  end
end
