defmodule Solution do
  @colors %{?r => 0, ?o => 1, ?y => 2, ?g => 3, ?b => 4, ?v => 5}

  defp read(path) do
    path
    |> File.read!()
    |> String.to_charlist()
    |> Enum.filter(&Map.has_key?(@colors, &1))
    |> Enum.map(&Map.fetch!(@colors, &1))
  end

  defp dist(from, to) do
    case Integer.mod(to - from, 6) do
      0 -> 6
      d -> d
    end
  end

  def p1(prog) do
    {total, _} =
      Enum.reduce(prog, {0, 0}, fn c, {sum, pos} -> {sum + dist(pos, c), c} end)

    total
  end

  def p2(prog) do
    counts = Enum.frequencies(prog)
    go(counts, 0, 0)
  end

  defp go(counts, pos, sum) when map_size(counts) == 0, do: sum || pos

  defp go(counts, pos, sum) do
    best = counts |> Map.keys() |> Enum.max_by(&dist(pos, &1))

    counts =
      case Map.fetch!(counts, best) do
        1 -> Map.delete(counts, best)
        n -> Map.put(counts, best, n - 1)
      end

    go(counts, best, sum + dist(pos, best))
  end

  def part1(path), do: path |> read() |> p1()
  def part2(path), do: path |> read() |> p2()
end
