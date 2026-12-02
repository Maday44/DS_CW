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

    state = %{
      parent: parent
    }

    state = %{
      parent: parent,
      files: List.to_tuple(files),
      nM: length(files),
      nR: nR,
      idle: [],
      pendingM: Enum.to_list(0..(nM - 1)//1),
      pendingR: Enum.to_list(0..(nR - 1)//1),
      map_out: %{},
      reduce_out: %{}
      running: %{}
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
          # TODO: add your code here
          # Don't forget to return state at the end
          state |> add_idle(pid) |> assign()

        # map worker completes
        {:map, pid, n, files} ->
          IO.puts("Got map task complete from worker #{inspect(pid)}")
          # TODO: add your code here
          # Don't forget to return state at the end
          state = finish(state,pid)

          state = if Map.has_key?(state.map_out, n) do state else
          %{state | map_out: Map.put(state.map_out,n,files), 
          pending_maps: List.delete(state.pending_maps, n)} end
        
        state |> add_idle(pid) |> assign()

        # reduce worker completes
        {:reduce, pid, n, file} ->
          IO.puts("Got reduce task complete from worker #{inspect(pid)}")
          # TODO: add your code here
          # Don't forget to return state at the end
          state = finish(state, pid)

          state =
            if Map.has_key?(state.reduce_out, n) do
              state
            else
              %{state | reduce_out: Map.put(state.reduce_out, n, file),
                        pending_reduces: List.delete(state.pending_reduces, n)}
            end

          if map_size(state.reduce_out) == state.nR do
            out = for r <- 0..(state.nR - 1)//1, do: Map.fetch!(state.reduce_out, r)
            send(state.parent, {:done, out})
            exit(:normal)
          end

          state |> add_idle(pid) |> assign()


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

        # straggler check (sent to ourselves by start_task/4)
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

        end # receive


    run(state)
  end # run

  # worker reported back: forget its assignment and cancel the timer
  defp finish(state, pid) do
    case Map.pop(state.running, pid) do
      {{_kind, _n, _uid, timer}, running} ->
        Process.cancel_timer(timer)
        %{state | running: running}

      {nil, _} ->
        state
    end
  end

  defp add_idle(state, pid) do
    if pid in state.idle, do: state, else: %{state | idle: state.idle ++ [pid]}
  end

  # make an unfinished task pending again (at the front, so it is picked up first)
  defp requeue(state, :map, n) do
    if Map.has_key?(state.map_out, n) or n in state.pending_maps,
      do: state,
      else: %{state | pending_maps: [n | state.pending_maps]}
  end

  defp requeue(state, :reduce, n) do
    if Map.has_key?(state.reduce_out, n) or n in state.pending_reduces,
      do: state,
      else: %{state | pending_reduces: [n | state.pending_reduces]}
  end

  # hand pending tasks to idle workers: maps first, reduces only after ALL maps are done
  defp assign(%{idle: []} = state), do: state

  defp assign(%{idle: [pid | idle]} = state) do
    cond do
      state.pending_maps != [] ->
        [n | rest] = state.pending_maps
        send(pid, {:map, n, elem(state.files, n), state.nR})
        assign(start_task(%{state | idle: idle, pending_maps: rest}, pid, :map, n))

      state.pending_reduces != [] and map_size(state.map_out) == state.nM ->
        [r | rest] = state.pending_reduces

        rfiles =
          for m <- 0..(state.nM - 1)//1,
              {^r, f} <- Map.fetch!(state.map_out, m),
              do: f

        send(pid, {:reduce, r, rfiles})
        assign(start_task(%{state | idle: idle, pending_reduces: rest}, pid, :reduce, r))

      true ->
        state
    end
  end

  # record the assignment and start its own 5s timer (every execution gets one)
  defp start_task(state, pid, kind, n) do
    uid = make_ref()
    timer = Process.send_after(self(), {:timeout, pid, uid}, @timeout)
    %{state | running: Map.put(state.running, pid, {kind, n, uid, timer})}
end
# module
