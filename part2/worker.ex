defmodule Worker do
  def init(mapf, reducef, hash, master) do
    state = %{
      mapf: mapf,
      reducef: reducef,
      hash: hash,
      master: master
    }

    send(master, {:idle, self()})
    run(state)
  end

  def run(state) do
    state =
      receive do
        # Map task from the master
        {:map, n, file, nR} ->
          IO.puts("Got map task from master")
          # TODO: add your code here
          # Don't forget to return state at the end
          list =
            state.mapf.(file, File.read!(file))
            |> Enum.group_by(fn {k, _v} -> state.hash.(k, nR) end)
            |> Enum.sort()
            |> Enum.map(fn {r, pairs} ->
              name = "mr-int-#{n}-#{r}-#{pid_name()}"
              File.write!(name, :erlang.term_to_binary(pairs))
              {r, name}
            end)

          send(state.master, {:map, self(), n, list})
          state

        # Reduce task from the master
        {:reduce, n, files} ->
          IO.puts("Got reduce task from master")
          # TODO: add your code here
          # Don't forget to return state at the end
          lines =
            files
            |> Enum.flat_map(fn f -> f |> File.read!() |> :erlang.binary_to_term() end)
            |> Enum.group_by(fn {k, _v} -> k end, fn {_k, v} -> v end)
            |> Enum.sort_by(fn {k, _vals} -> k end)
            |> Enum.map(fn {k, vals} ->
              "#{inspect({k, state.reducef.(k, vals)}, limit: :infinity, printable_limit: :infinity)}\n"
            end)

          name = "mr-out-#{n}-#{pid_name()}"
          File.write!(name, lines)
          send(state.master, {:reduce, self(), n, name})
          state
      end

    run(state)
  end

  defp pid_name do
    self() |> :erlang.pid_to_list() |> List.to_string() |> String.replace(~r/[^0-9.]/, "")
  end
end
