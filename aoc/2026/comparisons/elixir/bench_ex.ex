# In-process BEAM benchmark harness for AoC 2026 Elixir solutions (Days 1-7).
# Each timed run executes in a fresh process so heap garbage never spills over.

defmodule Comp.Bench do
  @tasks [
    {1, 1, Comp.Day01, :part_one},
    {1, 2, Comp.Day01, :part_two},
    {2, 1, Comp.Day02, :part_one},
    {2, 2, Comp.Day02, :part_two},
    {3, 1, Comp.Day03, :part_one},
    {3, 2, Comp.Day03, :part_two},
    {4, 1, Comp.Day04, :part_one},
    {4, 2, Comp.Day04, :part_two},
    {5, 1, Comp.Day05, :part_one},
    {5, 2, Comp.Day05, :part_two},
    {6, 1, Comp.Day06, :part_one},
    {6, 2, Comp.Day06, :part_two},
    {7, 1, Comp.Day07, :part_one},
    {7, 2, Comp.Day07, :part_two}
  ]

  def main([input_dir, runs_str]) do
    runs = String.to_integer(runs_str)
    entries = Enum.map(@tasks, &bench_one(input_dir, &1, runs))
    IO.puts("{\"lang\":\"Elixir\",\"results\":[" <> Enum.join(entries, ",") <> "]}")
  end

  defp bench_one(input_dir, {day, part, mod, fun}, runs) do
    day_dir = "Day" <> String.pad_leading(Integer.to_string(day), 2, "0")
    path = Path.join([input_dir, day_dir, "input.txt"])

    answer = call_isolated(mod, fun, path)
    _ = call_isolated(mod, fun, path)

    times =
      for _ <- 1..runs do
        time_isolated(mod, fun, path)
      end
      |> Enum.sort()

    min_ms = hd(times) / 1000.0
    med_ms = Enum.at(times, div(runs, 2)) / 1000.0

    :io_lib.format(
      "{\"day\":~p,\"part\":~p,\"answer\":\"~s\",\"min_ms\":~.4f,\"med_ms\":~.4f}",
      [day, part, to_string(answer), min_ms, med_ms]
    )
    |> IO.iodata_to_binary()
  end

  defp call_isolated(mod, fun, path) do
    self_pid = self()
    pid = spawn(fn -> send(self_pid, {:ok, self(), apply(mod, fun, [path])}) end)
    receive do {:ok, ^pid, res} -> res end
  end

  defp time_isolated(mod, fun, path) do
    self_pid = self()

    pid =
      spawn(fn ->
        t0 = System.monotonic_time(:microsecond)
        _ = apply(mod, fun, [path])
        t1 = System.monotonic_time(:microsecond)
        send(self_pid, {:done, self(), t1 - t0})
      end)

    receive do {:done, ^pid, elapsed} -> elapsed end
  end
end
