defmodule Master do
  # stragger up to 5 seconds
  @timeout 5_000

  def start(files, nR) do
    spawn(Master, :init, [files, nR, self()])
  end

  def wait_until_done() do
    receive do
      m -> m
    end
  end

  def init(files, nR, parent) do
    nM = length(files)

    state = %{
      parent: parent,
      files: List.to_tuple(files),
      nM: nM,
      nR: nR,
      idle: [],
      map_output: %{},
      reduce_output: %{},
      running: %{},
      pendingM: Enum.to_list(0..(nM - 1)//1),
      pendingR: Enum.to_list(0..(nR - 1)//1)
    }

    run(state)
  end

  def run(state) do
    state =
      receive do
        # idle worker handshake
        {:idle, pid} ->
          IO.puts("Got idle from worker #{inspect(pid)}: handshake")
          Process.monitor(pid)
          # woker avaiablehangle idle workers, worker end taks and is freed up again
          free_worker(state, pid)

        # map worker completes
        {:map, pid, n, files} ->
          IO.puts("Got map task complete from worker #{inspect(pid)}")

          {state, matched?} = finish(state, pid, :map, n)

          state =
            if Map.has_key?(state.map_output, n) do
              state
            else
              %{
                state
                | map_output: Map.put(state.map_output, n, files),
                  pendingM: List.delete(state.pendingM, n)
              }
            end

          if matched?, do: free_worker(state, pid), else: assign(state)

        # reduce worker completes
        {:reduce, pid, n, file} ->
          IO.puts("Got reduce task complete from worker #{inspect(pid)}")

          {state, matched?} = finish(state, pid, :reduce, n)

          state =
            if Map.has_key?(state.reduce_output, n) do
              state
            else
              %{
                state
                | reduce_output: Map.put(state.reduce_output, n, file),
                  pendingR: List.delete(state.pendingR, n)
              }
            end

          if map_size(state.reduce_output) == state.nR do
            out = for r <- 0..(state.nR - 1)//1, do: Map.fetch!(state.reduce_output, r)
            send(state.parent, {:done, out})
            exit(:normal)
          end

          if matched?, do: free_worker(state, pid), else: assign(state)

        # failed worker
        {:DOWN, _, :process, pid, reason} ->
          IO.puts("worker #{inspect(pid)} is down (#{inspect(reason)})")
          state = %{state | idle: List.delete(state.idle, pid)}

          case Map.pop(state.running, pid) do
            {{kind, n, _uid, timer}, running} ->
              Process.cancel_timer(timer)
              %{state | running: running} |> requeue(kind, n) |> assign()

            {nil, _} ->
              assign(state)
          end

        # straggler check (sent to ourselves by start/4)
        {:timeout, pid, uid} ->
          case Map.get(state.running, pid) do
            {kind, n, ^uid, _timer} ->
              # give up waiting; the straggler is not stopped and may still finish
              %{state | running: Map.delete(state.running, pid)}
              |> requeue(kind, n)
              |> assign()

            _ ->
              state
          end
      end

    # receive

    run(state)
  end

  # run

  # helper functions

  # when worker become free
  defp free_worker(state, pid) do
    state |> add_idle(pid) |> assign()
  end

  # worker reported back: forget its assignment and cancel the timer only if it matches the active task
  defp finish(state, pid, kind, n) do
    case Map.get(state.running, pid) do
      {^kind, ^n, _uid, timer} ->
        Process.cancel_timer(timer)
        {%{state | running: Map.delete(state.running, pid)}, true}

      nil ->
        {state, true}

      _other_tasks ->
        {state, false}
    end
  end

  # makes the unfinished task pending again
  defp requeue(state, :map, n) do
    if Map.has_key?(state.map_output, n) or n in state.pendingM,
      do: state,
      else: %{state | pendingM: [n | state.pendingM]}
  end

  defp requeue(state, :reduce, n) do
    if Map.has_key?(state.reduce_output, n) or n in state.pendingR,
      do: state,
      else: %{state | pendingR: [n | state.pendingR]}
  end

  defp add_idle(state, pid) do
    if pid in state.idle, do: state, else: %{state | idle: state.idle ++ [pid]}
  end

  # hand pending tasks to idle workers: maps first, reduces only after ALL maps are done
  defp assign(%{idle: []} = state), do: state

  defp assign(%{idle: [pid | idle]} = state) do
    cond do
      state.pendingM != [] ->
        [n | rest] = state.pendingM
        send(pid, {:map, n, elem(state.files, n), state.nR})
        assign(start(%{state | idle: idle, pendingM: rest}, pid, :map, n))

      state.pendingR != [] and map_size(state.map_output) == state.nM ->
        [r | rest] = state.pendingR

        rfiles =
          for m <- 0..(state.nM - 1)//1,
              {^r, f} <- Map.fetch!(state.map_output, m),
              do: f

        send(pid, {:reduce, r, rfiles})
        assign(start(%{state | idle: idle, pendingR: rest}, pid, :reduce, r))

      true ->
        state
    end
  end

  # record the assignment and start its own 5s timer (every execution gets one)
  defp start(state, pid, kind, n) do
    uid = make_ref()
    timer = Process.send_after(self(), {:timeout, pid, uid}, @timeout)
    %{state | running: Map.put(state.running, pid, {kind, n, uid, timer})}
  end
end

# module
