defmodule AiHub.JobsTest do
  use AiHub.DataCase, async: true

  import AiHub.Test.Files

  alias AiHub.{Jobs, Storage}
  alias AiHub.Jobs.Job

  @schema %{
    "type" => "object",
    "required" => ["title"],
    "properties" => %{"title" => %{"type" => "string", "examples" => ["Żurek"]}}
  }

  defp errors(changeset), do: errors_on(changeset)

  describe "create_job/2" do
    test "queues a generate job" do
      assert {:ok, job} =
               Jobs.create_job(%{
                 "kind" => "generate",
                 "prompt" => "Hi",
                 "client" => "masterchef"
               })

      assert job.status == "queued"
      assert job.input == %{"prompt" => "Hi", "options" => %{}}
    end

    test "accepts the schema and options as JSON text (multipart requests)" do
      {:ok, job} =
        Jobs.create_job(%{
          "kind" => "generate",
          "prompt" => "Hi",
          "schema" => Jason.encode!(@schema),
          "options" => ~s({"temperature": 0.3})
        })

      assert job.input["schema"] == @schema
      assert job.input["options"] == %{"temperature" => 0.3}
    end

    test "checks the fields each kind needs" do
      assert {:error, cs} = Jobs.create_job(%{"kind" => "generate"})
      assert errors(cs).prompt == ["can't be blank"]

      assert {:error, cs} = Jobs.create_job(%{"kind" => "transcribe"})
      assert errors(cs).files == ["must be exactly one audio file"]

      assert {:error, cs} =
               Jobs.create_job(%{"kind" => "vision", "prompt" => "?"}, [
                 upload("a.m4a", "audio/mp4")
               ])

      assert errors(cs).files == ["must all be images"]

      assert {:error, cs} =
               Jobs.create_job(%{"kind" => "generate", "prompt" => "?"}, [
                 upload("a.jpg", "image/jpeg")
               ])

      assert [_] = errors(cs).files

      assert {:error, cs} = Jobs.create_job(%{"kind" => "paint"})
      assert [_] = errors(cs).kind
    end

    test "rejects bad schemas, options and callback URLs" do
      base = %{"kind" => "generate", "prompt" => "Hi"}

      assert {:error, cs} = Jobs.create_job(Map.put(base, "schema", "not json"))
      assert errors(cs).schema == ["must be a JSON object"]

      assert {:error, cs} = Jobs.create_job(Map.put(base, "schema", %{"type" => 12}))
      assert [message] = errors(cs).schema
      assert message =~ "is not a valid JSON schema"

      assert {:error, cs} = Jobs.create_job(Map.put(base, "options", "[1]"))
      assert errors(cs).options == ["must be a JSON object"]

      assert {:error, cs} = Jobs.create_job(Map.put(base, "callback_url", "ftp://x"))
      assert errors(cs).callback_url == ["must be an http(s) URL"]
    end

    test "keeps uploaded files until the job finishes" do
      {:ok, job} =
        Jobs.create_job(%{"kind" => "transcribe"}, [upload("nagranie 1.m4a", "audio/mp4", "abc")])

      assert [%{"filename" => "nagranie_1.m4a", "size" => 3, "path" => path}] = job.files
      assert File.read!(path) == "abc"

      Jobs.run_next()
      refute File.exists?(Storage.dir(job.id))
    end
  end

  describe "running" do
    test "runs jobs oldest first and reports queue positions" do
      {:ok, first} = Jobs.create_job(%{"kind" => "generate", "prompt" => "first"})
      {:ok, second} = Jobs.create_job(%{"kind" => "generate", "prompt" => "second"})

      assert Jobs.queue_position(first) == 1
      assert Jobs.queue_position(second) == 2

      assert %Job{id: id, status: "succeeded"} = Jobs.run_next()
      assert id == first.id
      assert Jobs.queue_position(Jobs.get_job(second.id)) == 1
      assert Jobs.queue_position(Jobs.get_job(first.id)) == nil
    end

    test "returns nil when nothing waits" do
      assert Jobs.run_next() == nil
    end

    test "a generate job with a schema returns parsed JSON" do
      {:ok, _} =
        Jobs.create_job(%{"kind" => "generate", "prompt" => "Przepis", "schema" => @schema})

      job = Jobs.run_next()

      assert job.result["json"] == %{"title" => "Żurek"}
      assert job.result["model"] == "fake"
      assert is_integer(job.result["duration_ms"])
    end

    test "transcribe and vision jobs run with the fake backends" do
      {:ok, _} = Jobs.create_job(%{"kind" => "transcribe"}, [upload("memo.m4a", "audio/mp4")])
      assert Jobs.run_next().result["text"] =~ "memo.m4a"

      {:ok, _} =
        Jobs.create_job(%{"kind" => "vision", "prompt" => "Co to?"}, [
          upload("a.jpg", "image/jpeg")
        ])

      assert Jobs.run_next().result["text"] =~ "1 image(s)"
    end

    test "a finished or cancelled job is not finished again" do
      {:ok, job} = Jobs.create_job(%{"kind" => "generate", "prompt" => "Hi"})
      assert {:ok, %Job{status: "cancelled"}} = Jobs.cancel(job)
      assert {:error, :finished} = Jobs.cancel(job)
      assert {:error, :not_running} = Jobs.finish(job, {:ok, %{"text" => "late"}})
      assert Jobs.run_next() == nil
    end

    test "jobs left running by a restart go back to the queue" do
      {:ok, job} = Jobs.create_job(%{"kind" => "generate", "prompt" => "Hi"})
      %Job{status: "running"} = Jobs.claim_next()

      assert {1, _} = Jobs.requeue_running()
      assert Jobs.get_job(job.id).status == "queued"
    end

    test "purge deletes old finished jobs only" do
      {:ok, old} = Jobs.create_job(%{"kind" => "generate", "prompt" => "old"})
      Jobs.run_next()
      {:ok, waiting} = Jobs.create_job(%{"kind" => "generate", "prompt" => "waiting"})

      Repo.update_all(from(j in Job, where: j.id == ^old.id),
        set: [finished_at: ~U[2020-01-01 00:00:00Z]]
      )

      assert Jobs.purge(7) == 1
      assert Jobs.get_job(old.id) == nil
      assert Jobs.get_job(waiting.id)
    end
  end
end
