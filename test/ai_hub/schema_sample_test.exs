defmodule AiHub.SchemaSampleTest do
  use ExUnit.Case, async: true

  alias AiHub.SchemaSample

  @recipe_schema %{
    "type" => "object",
    "required" => ["title", "servings", "sections", "difficulty"],
    "properties" => %{
      "title" => %{"type" => "string", "examples" => ["Pierogi ruskie"]},
      "servings" => %{"type" => ["integer", "null"], "minimum" => 1},
      "difficulty" => %{"enum" => ["easy", "hard"]},
      "vegetarian" => %{"type" => "boolean"},
      "sections" => %{
        "type" => "array",
        "minItems" => 2,
        "items" => %{
          "type" => "object",
          "required" => ["name", "quantity"],
          "properties" => %{
            "name" => %{"type" => "string", "minLength" => 12},
            "quantity" => %{
              "anyOf" => [%{"type" => "number", "exclusiveMinimum" => 0}, %{"type" => "null"}]
            }
          }
        }
      }
    }
  }

  test "builds a value that matches the schema" do
    value = SchemaSample.build(@recipe_schema)

    assert :ok =
             ExJsonSchema.Validator.validate(ExJsonSchema.Schema.resolve(@recipe_schema), value)
  end

  test "uses examples and enums, and fills arrays up to minItems" do
    value = SchemaSample.build(@recipe_schema)

    assert value["title"] == "Pierogi ruskie"
    assert value["difficulty"] == "easy"
    assert value["servings"] == 1
    assert length(value["sections"]) == 2
    assert value["vegetarian"] == false
  end

  test "builds simple values" do
    assert SchemaSample.build(%{"type" => "string"}) == "fake value"
    assert SchemaSample.build(%{"const" => 7}) == 7
    assert SchemaSample.build(%{"type" => "array", "items" => %{"type" => "integer"}}) == [1]
  end
end
