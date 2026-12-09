Code.require_file("master.ex")
Code.require_file("worker.ex")
Code.require_file("mr_job.ex")

wc_path = Path.expand("word_count.ex")
ix_path = Path.expand("indexer.ex")
[wc_m, wc_r] = MRJob.load_mr(wc_path)

# Switch into tests/ so relative paths ("tests/test_short_1/...") match expected outputs
File.cd!("tests")

default_hash = fn k, r -> rem(:erlang.phash2(k), r) end
custom_hash = fn k, r -> rem(String.length(k), r) end

parse_outputs = fn out_files ->
  out_files
  |> Enum.flat_map(fn f -> File.read!(f) |> String.split("\n", trim: true) end)
  |> Enum.map(fn line -> Code.eval_string(line) |> elem(0) end)
  |> Enum.sort()
end

load_expected = fn folder, suffix ->
  File.read!("tests/test_out/#{folder}_#{suffix}/mr-out-0")
  |> String.split("\n", trim: true)
  |> Enum.map(fn line -> Code.eval_string(line) |> elem(0) end)
  |> Enum.sort()
end

get_files = fn folder ->
  File.ls!("tests/#{folder}")
  |> Enum.sort()
  |> Enum.map(&"tests/#{folder}/#{&1}")
end

# 1. Small & Large Inputs (WordCount + Indexer)
for {size_label, folder, nR, hash_fn} <- [
      {"Small inputs", "test_short_1", 3, default_hash},
      {"Large inputs", "test_long_10", 4, custom_hash}
    ],
    {prog_label, prog_file, suffix} <- [
      {"word count", wc_path, "word_count"},
      {"indexer", ix_path, "indexer"}
    ] do
  files = get_files.(folder)
  expected = load_expected.(folder, suffix)
  {:done, out_files} = MRJob.run(prog_file, files, nR, 4, hash_fn)
  actual = parse_outputs.(out_files)

  IO.puts("[Part 2] #{size_label}, #{prog_label}: #{if actual == expected, do: "PASS", else: "FAIL"}")
end

# 2. Empty Reduce Tasks (nR = 25 on small input)
for {prog_label, prog_file, suffix} <- [
      {"word count", wc_path, "word_count"},
      {"indexer", ix_path, "indexer"}
    ] do
  files = get_files.("test_short_1")
  expected = load_expected.("test_short_1", suffix)
  {:done, out_files} = MRJob.run(prog_file, files, 25, 4, default_hash)
  actual = parse_outputs.(out_files)

  IO.puts("[Part 2] Empty reduce tasks, #{prog_label}: #{if actual == expected, do: "PASS", else: "FAIL"}")
end

# 3. Fault Tolerance: Crashes & Stragglers
files = get_files.("test_long_10")
expected = load_expected.("test_long_10", "word_count")

crasher = fn master ->
  send(master, {:idle, self()})
  receive do
    _ ->
      Process.sleep(200)
      exit(:boom)
  end
end

early_dead = fn master ->
  send(master, {:idle, self()})
  exit(:immediate_death)
end

straggler = fn master ->
  send(master, {:idle, self()})
  receive do
    _ -> Process.sleep(:infinity)
  end
end

good = fn master -> Worker.init(wc_m, wc_r, default_hash, master) end

for {label, spawners} <- [
      {"Workers crash after accepting task", [early_dead, crasher, crasher, good, good]},
      {"Workers are stragglers", [straggler, straggler, good, good]},
      {"Combined crashes + stragglers", [early_dead, crasher, straggler, good, good]}
    ] do
  mp = Master.start(files, 4)
  ws = Enum.map(spawners, fn f -> spawn(fn -> f.(mp) end) end)
  {:done, out_files} = Master.wait_until_done()
  actual = parse_outputs.(out_files)
  Enum.each(ws, &Process.exit(&1, :kill))

  IO.puts("[Part 2] #{label}: #{if actual == expected, do: "PASS", else: "FAIL"}")
end