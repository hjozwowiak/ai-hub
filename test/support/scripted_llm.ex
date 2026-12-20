defmodule AiHub.Test.ScriptedLLM do
  @moduledoc """
  A model for tests that gives prepared answers in order, from an Agent the test starts
  with `start/1`. An answer can be:

    * `{:ok, text}` or `{:error, message}`
    * `{:wait, pid}` – tells `pid` it started (`{:llm_started, self()}`), then waits for
      `:continue`; for testing timeouts and cancellation

  It records each request, so tests can check retries.
  """
  @behaviour AiHub.Backends.LLM

  def start(answers) do
    {:ok, _pid} = Agent.start_link(fn -> %{answers: answers, requests: []} end, name: __MODULE__)
    :ok
  end

  def requests, do: Agent.get(__MODULE__, &Enum.reverse(&1.requests))

  @impl true
  def generate(request) do
    answer =
      Agent.get_and_update(__MODULE__, fn %{answers: [answer | rest], requests: requests} ->
        {answer, %{answers: rest, requests: [request | requests]}}
      end)

    case answer do
      {:ok, text} ->
        {:ok, %{text: text, model: "scripted"}}

      {:error, message} ->
        {:error, message}

      {:wait, pid} ->
        send(pid, {:llm_started, self()})

        receive do
          :continue -> {:ok, %{text: "late", model: "scripted"}}
        end
    end
  end

  @impl true
  def health, do: %{"backend" => "scripted", "status" => "ok"}
end
