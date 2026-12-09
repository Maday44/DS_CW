Code.require_file("master.ex")
Code.require_file("worker.ex")
Code.require_file("mr_job.ex")

base = "tests/tests"
hash = fn k, r -> rem(:erlang.phash2(k), r) end
n = fn s -> s |> String.replace("\r\n", "\n") |> String.replace("tests/tests/", "tests/") end

tests =
  File.ls!(base)
  |> Enum.filter(&String.starts_with?(&1, "test_"))
  |> Enum.reject(&(&1 == "test_out"))
  |> Enum.sort()

for t <- tests, {prog, suffix} <- [{"word_count.ex", "word_count"}, {"indexer.ex", "indexer"}] do
  files = File.ls!("#{base}/#{t}") |> Enum.sort() |> Enum.map(&"#{base}/#{t}/#{&1}")
  MRJob.run(prog, files, 4, 3, hash)
  expected = File.read!("#{base}/test_out/#{t}_#{suffix}/mr-out-0")
  IO.puts("RESULT #{t} #{suffix}: #{n.(File.read!("mr_out_all")) == n.(expected)}")
end