Code.require_file("master.ex")
Code.require_file("worker.ex")
Code.require_file("mr_job.ex")

base = "tests/tests"
t = "test_long_10"
hash = fn k, r -> rem(:erlang.phash2(k), r) end

files =
  File.ls!("#{base}/#{t}")
  |> Enum.sort()
  |> Enum.map(&"#{base}/#{t}/#{&1}")

[m, r] = MRJob.load_mr("word_count.ex")

expected =
  File.read!("#{base}/test_out/#{t}_word_count/mr-out-0")
  |> String.split("\n", trim: true)
  |> Enum.sort()

# accepts a task, waits a bit, then crashes
crasher = fn master ->
  send(master, {:idle, self()})
  receive do
    _ ->
      Process.sleep(300)
      exit(:boom)
  end
end

# accepts a task and never completes it
straggler = fn master ->
  send(master, {:idle, self()})
  receive do
    _ -> Process.sleep(:infinity)
  end
end

# a normal worker
good = fn master -> Worker.init(m, r, hash, master) end

run = fn name, spawners ->
  mp = Master.start(files, 4)
  ws = Enum.map(spawners, fn f -> spawn(fn -> f.(mp) end) end)
  {:done, outs} = Master.wait_until_done()

  out =
    outs
    |> Enum.flat_map(fn f -> File.read!(f) |> String.split("\n", trim: true) end)
    |> Enum.sort()

  IO.puts("RESULT #{name}: #{out == expected}")
  Enum.each(ws, &Process.exit(&1, :kill))
end

run.("crashers + good", [crasher, crasher, good, good])
run.("stragglers + good", [straggler, straggler, good])
run.("mixed", [straggler, crasher, good])