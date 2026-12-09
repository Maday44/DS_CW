Code.require_file("mrseq.ex")
[wc_map, wc_red] = MRSeq.load_mr("word_count.ex")
[ix_map, ix_red] = MRSeq.load_mr("indexer.ex")

# Change directory so relative file paths ("tests/test_short_1/...") match expected output
File.cd!("mrseq-tests/mrseq-tests")

folders = [
  "test_short_1",
  "test_short_3",
  "test_short_5_one_key",
  "test_short_10",
  "test_long_1",
  "test_long_2_uneven",
  "test_long_7",
  "test_long_10"
]

programs = [
  {"word count", wc_map, wc_red, "word_count"},
  {"indexer", ix_map, ix_red, "indexer"}
]

for folder <- folders,
    {prog_label, mapf, reducef, out_suffix} <- programs do
  files =
    File.ls!("tests/#{folder}")
    |> Enum.sort()
    |> Enum.map(&"tests/#{folder}/#{&1}")

  expected =
    File.read!("tests/test_out/#{folder}_#{out_suffix}/mr-out-0")
    |> String.split("\n", trim: true)
    |> Enum.map(fn line -> Code.eval_string(line) |> elem(0) end)

  intermediate = MRSeq.map_phase(files, mapf)
  actual = MRSeq.reduce_phase(intermediate, reducef)
  shuffled_actual = MRSeq.reduce_phase(Enum.shuffle(intermediate), reducef)

  pass? = actual == expected and shuffled_actual == expected
  IO.puts("[Part 1] #{folder} (#{prog_label}): #{if pass?, do: "PASS", else: "FAIL"}")
end