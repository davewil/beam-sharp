defmodule Solution do
  defp load(path) do
    path
    |> File.read!()
    |> String.replace(~r/[^roygbv]/, "")
    |> String.to_charlist()
    |> Enum.map(fn c -> Enum.find_index(~c"roygbv", &(&1 == c)) end)
  end

  defp dist(p, c) do
    case Integer.mod(c - p, 6) do
      0 -> 6
      d -> d
    end
  end

  def part1(path) do
    {_, t} = Enum.reduce(load(path), {0, 0}, fn c, {p, t} -> {c, t + dist(p, c)} end)
    t
  end

  def part2(path) do
    counts = load(path) |> Enum.frequencies()
    go(0, counts, Enum.sum(Map.values(counts)), 0)
  end

  defp go(_, _, 0, t), do: t

  defp go(p, counts, n, t) do
    {c, _} =
      counts |> Enum.filter(fn {_, k} -> k > 0 end) |> Enum.max_by(fn {c, _} -> dist(p, c) end)

    go(c, Map.update!(counts, c, &(&1 - 1)), n - 1, t + dist(p, c))
  end
end
