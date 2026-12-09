Code.require_file("master.ex")
Code.require_file("worker.ex")
Code.require_file("mr_job.ex")

base = "tests/tests"
hash = fn k, r -> rem(:erlang.phash2(k), r) end
n = fn s -> s |> String.replace("\r\n", "\n") |> String.replace("tests/tests/", "tests/") end

# {test folder, program, suffix, nR, nW}
cases = [
  {"test_short_3", "word_count.ex", "word_count", 4, 1},
  {"test_short_1", "indexer.ex", "indexer", 4, 10},
  {"test_long_7", "word_count.ex", "word_count", 4, 2},
  {"test_short_5_one_key", "word_count.ex", "word_count", 4, 3}
]

for {t, prog, suffix, nR, nW} <- cases do
  files = File.ls!("#{base}/#{t}") |> Enum.sort() |> Enum.map(&"#{base}/#{t}/#{&1}")
  MRJob.run(prog, files, nR, nW, hash)
  expected = File.read!("#{base}/test_out/#{t}_#{suffix}/mr-out-0")
  IO.puts("RESULT #{t} #{suffix} nR=#{nR} nW=#{nW}: #{n.(File.read!("mr_out_all")) == n.(expected)}")
end

files = File.ls!("#{base}/test_short_3") |> Enum.sort() |> Enum.map(&"#{base}/test_short_3/#{&1}")
[m, r] = MRJob.load_mr("word_count.ex")
mp = Master.start(files, 4)
spawn(fn -> Process.sleep(1500); Worker.init(m, r, hash, mp) end)
{:done, outs} = Master.wait_until_done()
IO.puts("RESULT late joiner only: #{length(outs) == 4}")