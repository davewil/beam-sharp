defmodule Solution do
  @colors %{?r => 0, ?o => 1, ?y => 2, ?g => 3, ?b => 4, ?v => 5}

  defp programs(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(fn l -> l |> String.to_charlist() |> Enum.map(&Map.fetch!(@colors, &1)) end)
  end

  defp dist(cur, t), do: rem(t - cur - 1 + 12, 6) + 1

  def part1(path) do
    programs(path) |> Enum.map(&run1/1) |> Enum.sum()
  end

  defp run1(prog) do
    {_, total} =
      Enum.reduce(prog, {0, 0}, fn t, {cur, acc} -> {t, acc + dist(cur, t)} end)

    total
  end

  def part2(path) do
    programs(path) |> Enum.map(&run2/1) |> Enum.sum()
  end

  defp run2(prog), do: go(0, Enum.frequencies(prog), 0)

  defp go(cur, counts, acc) do
    if map_size(counts) == 0 do
      acc
    else
      {t, _} = Enum.max_by(counts, fn {t, _} -> dist(cur, t) end)

      counts =
        case Map.fetch!(counts, t) do
          1 -> Map.delete(counts, t)
          n -> Map.put(counts, t, n - 1)
        end

      go(t, counts, acc + dist(cur, t))
    end
  end
end
