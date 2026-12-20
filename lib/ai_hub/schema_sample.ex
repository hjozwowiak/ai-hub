defmodule AiHub.SchemaSample do
  @moduledoc """
  Builds a value that matches a JSON schema, for the fake model. A schema's `examples`
  (or `default`, `const`, `enum`) are used first, so clients can make fake answers look
  real by putting examples in their schemas (models ignore them or find them helpful).
  Otherwise every property is filled with a placeholder of the right type, and arrays
  get `minItems` items (at least one).

  Covers the parts of JSON Schema that structured-output schemas use: type (also a list),
  properties, items, enum, const, anyOf/oneOf/allOf, minimum, minLength, minItems.
  `$ref` is not followed.
  """

  def build(schema), do: build(schema, "value")

  defp build(%{"const" => value}, _name), do: value
  defp build(%{"examples" => [example | _]}, _name), do: example
  defp build(%{"default" => value}, _name), do: value
  defp build(%{"enum" => [first | _]}, _name), do: first
  defp build(%{"anyOf" => [first | _]}, name), do: build(first, name)
  defp build(%{"oneOf" => [first | _]}, name), do: build(first, name)

  defp build(%{"allOf" => parts}, name) when is_list(parts) do
    parts |> Enum.reduce(%{}, &deep_merge(&2, &1)) |> build(name)
  end

  defp build(%{"type" => types} = schema, name) when is_list(types) do
    type = Enum.find(types, &(&1 != "null")) || "null"
    build(Map.put(schema, "type", type), name)
  end

  defp build(%{"type" => "object"} = schema, _name) do
    schema
    |> Map.get("properties", %{})
    |> Map.new(fn {key, property} -> {key, build(property, key)} end)
  end

  defp build(%{"type" => "array"} = schema, name) do
    count = max(Map.get(schema, "minItems", 1), 1)
    item = Map.get(schema, "items", %{"type" => "string"})
    for _ <- 1..count, do: build(item, name)
  end

  defp build(%{"type" => "string"} = schema, name) do
    text = "fake #{name}"
    min = Map.get(schema, "minLength", 0)
    if String.length(text) < min, do: String.pad_trailing(text, min, "."), else: text
  end

  defp build(%{"type" => "integer"} = schema, _name), do: number(schema, 1)
  defp build(%{"type" => "number"} = schema, _name), do: number(schema, 1.5)
  defp build(%{"type" => "boolean"}, _name), do: false
  defp build(%{"type" => "null"}, _name), do: nil

  defp build(%{"properties" => _} = schema, name),
    do: build(Map.put(schema, "type", "object"), name)

  defp build(_schema, name), do: "fake #{name}"

  defp number(schema, fallback) do
    cond do
      is_number(schema["minimum"]) -> max(schema["minimum"], fallback)
      is_number(schema["exclusiveMinimum"]) -> schema["exclusiveMinimum"] + 1
      true -> fallback
    end
  end

  defp deep_merge(left, right) do
    Map.merge(left, right, fn
      _key, %{} = l, %{} = r -> deep_merge(l, r)
      _key, l, r when is_list(l) and is_list(r) -> Enum.uniq(l ++ r)
      _key, _l, r -> r
    end)
  end
end
