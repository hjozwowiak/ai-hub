defmodule AiHub.RunnerTest do
  # Starts the real runner with a scripted model and shared database access.
  use AiHub.DataCase, async: false

  alias AiHub.{Jobs, Runner, Test.ScriptedLLM}

  setup do
    backends = Application.fetch_env!(:ai_hub, AiHub.Backends)
    runner = Application.get_env(:ai_hub, Runner)
    Application.put_env(:ai_hub, AiHub.Backends, Keyword.put(backends, :llm, ScriptedLLM))

    on_exit(fn ->
      Application.put_env(:ai_hub, AiHub.Backends, backends)
      Application.put_env(:ai_hub, Runner, runner)
    end)
  end

  defp create(prompt) do
    {:ok, job} = Jobs.create_job(%{"kind" => "generate", "prompt" => prompt})
    job
  end

  # Waits until the runner has handled what it was sent, then reads the job.
  defp settled(job) do
    _ = :sys.get_state(Runner)
    _ = :sys.get_state(Runner)
    Jobs.get_job(job.id)
  end

  test "runs queued jobs one after another" do
    ScriptedLLM.start([{:wait, self()}, {:ok, "second"}])
    first = create("first")
    second = create("second")

    start_supervised!(Runner)
    assert_receive {:llm_started, model}

    # One at a time: the second waits while the first runs.
    assert Jobs.get_job(first.id).status == "running"
    assert Jobs.get_job(second.id).status == "queued"

    send(model, :continue)
    ref = Process.monitor(model)
    assert_receive {:DOWN, ^ref, :process, _, _}

    assert settled(first).result["text"] == "late"
    assert settled(second).result["text"] == "second"
  end

  test "stops a job that takes too long" do
    Application.put_env(:ai_hub, Runner, job_timeout_ms: 50, keep_days: 7)
    ScriptedLLM.start([{:wait, self()}])
    job = create("slow")

    start_supervised!(Runner)
    assert_receive {:llm_started, model}
    ref = Process.monitor(model)
    assert_receive {:DOWN, ^ref, :process, _, :killed}

    assert %{status: "failed", error: error} = settled(job)
    assert error =~ "took longer than"
  end

  test "cancels a running job" do
    ScriptedLLM.start([{:wait, self()}])
    job = create("cancel me")

    start_supervised!(Runner)
    assert_receive {:llm_started, model}
    ref = Process.monitor(model)

    assert {:ok, %{status: "cancelled"}} = Runner.cancel(job)
    assert_receive {:DOWN, ^ref, :process, _, :killed}
    assert settled(job).status == "cancelled"
  end
end
