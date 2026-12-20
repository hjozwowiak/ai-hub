defmodule AiHub.Runner do
  @moduledoc """
  Runs queued jobs one at a time, oldest first.

  The work runs in a task, so the runner stays responsive: it can stop a job that takes
  longer than `:job_timeout_ms` or that a client cancels. On start, jobs left running by
  a crash or restart go back to the queue. Every hour, old finished jobs are deleted.

  New jobs wake the runner (`notify/0`); a tick every few seconds catches anything else.
  """
  use GenServer
  require Logger

  alias AiHub.{Executor, Jobs}

  @tick_ms 5_000
  @purge_every_ms 3_600_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc "Wakes the runner after a job was queued."
  def notify do
    case Process.whereis(__MODULE__) do
      nil -> :ok
      pid -> send(pid, :work)
    end

    :ok
  end

  @doc "Cancels a job: stops it if it is running, or takes it out of the queue."
  def cancel(job) do
    case Process.whereis(__MODULE__) do
      nil -> Jobs.cancel(job)
      pid -> GenServer.call(pid, {:cancel, job})
    end
  end

  @impl true
  def init(_opts) do
    {count, _} = Jobs.requeue_running()
    if count > 0, do: Logger.info("Requeued #{count} job(s) that were running before a restart")

    send(self(), :work)
    Process.send_after(self(), :tick, @tick_ms)
    {:ok, %{job: nil, task: nil, timer: nil, purged_at: nil}}
  end

  @impl true
  def handle_info(:work, %{task: nil} = state), do: {:noreply, start_next(state)}
  def handle_info(:work, state), do: {:noreply, state}

  def handle_info(:tick, state) do
    Process.send_after(self(), :tick, @tick_ms)
    send(self(), :work)
    {:noreply, maybe_purge(state)}
  end

  # The task finished.
  def handle_info({ref, outcome}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])
    Jobs.finish(state.job, outcome)
    {:noreply, done(state)}
  end

  # The task crashed.
  def handle_info({:DOWN, ref, :process, _pid, reason}, %{task: %Task{ref: ref}} = state) do
    Jobs.finish(state.job, {:error, "the job crashed: #{inspect(reason, limit: 20)}"})
    {:noreply, done(state)}
  end

  def handle_info({:timeout, ref}, %{task: %Task{ref: ref}} = state) do
    Task.shutdown(state.task, :brutal_kill)
    minutes = div(timeout_ms(), 60_000)

    Jobs.finish(
      state.job,
      {:error, "the job took longer than #{minutes} minutes and was stopped"}
    )

    {:noreply, done(state)}
  end

  # Messages about a task that is already gone.
  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def handle_call({:cancel, job}, _from, %{job: %{id: id}} = state) when id == job.id do
    Task.shutdown(state.task, :brutal_kill)
    result = Jobs.cancel(job)
    {:reply, result, done(state)}
  end

  def handle_call({:cancel, job}, _from, state), do: {:reply, Jobs.cancel(job), state}

  defp start_next(state) do
    case Jobs.claim_next() do
      nil ->
        state

      job ->
        Logger.info("Running #{job.kind} job #{job.id} from #{job.client || "unknown client"}")
        task = Task.Supervisor.async_nolink(AiHub.TaskSupervisor, fn -> Executor.run(job) end)
        timer = Process.send_after(self(), {:timeout, task.ref}, timeout_ms())
        %{state | job: job, task: task, timer: timer}
    end
  end

  defp done(state) do
    if state.timer, do: Process.cancel_timer(state.timer)
    send(self(), :work)
    %{state | job: nil, task: nil, timer: nil}
  end

  defp maybe_purge(state) do
    now = System.monotonic_time(:millisecond)

    if state.purged_at == nil or now - state.purged_at >= @purge_every_ms do
      count = Jobs.purge(config(:keep_days) || 7)
      if count > 0, do: Logger.info("Deleted #{count} old finished job(s)")
      %{state | purged_at: now}
    else
      state
    end
  end

  defp timeout_ms, do: config(:job_timeout_ms) || 900_000

  defp config(key), do: Application.get_env(:ai_hub, __MODULE__, [])[key]
end
