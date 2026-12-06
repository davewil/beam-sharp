defmodule Solution do
  # Input may hold several maps separated by blank lines; answers are summed.
  defp maps(path) do
    path
    |> File.read!()
    |> String.split(~r/\r?\n\s*\r?\n/, trim: true)
    |> Enum.map(fn block ->
      for {line, y} <- block |> String.split(~r/\r?\n/, trim: true) |> Enum.with_index(),
          {c, x} <- line |> String.graphemes() |> Enum.with_index(),
          c == "#",
          into: MapSet.new(),
          do: {x, y}
    end)
  end

  def part1(path) do
    maps(path) |> Enum.map(&count(&1, false)) |> Enum.sum()
  end

  def part2(path) do
    maps(path) |> Enum.map(&count(&1, true)) |> Enum.sum()
  end

  defp count(set, rotated) do
    pts = MapSet.to_list(set)

    n =
      for {x1, y1} <- pts,
          {x2, y2} <- pts,
          {x1, y1} != {x2, y2},
          rotated or (y1 == y2 and x2 > x1),
          dx = x2 - x1,
          dy = y2 - y1,
          MapSet.member?(set, {x2 - dy, y2 + dx}),
          MapSet.member?(set, {x1 - dy, y1 + dx}),
          reduce: 0 do
        acc -> acc + 1
      end

    if rotated, do: div(n, 4), else: n
  end
end
