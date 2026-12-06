defmodule Solution do
  def part1(path), do: solve(path, true)
  def part2(path), do: solve(path, false)

  defp solve(path, axis_only) do
    File.read!(path)
    |> String.split(~r/\r?\n\s*\r?\n/, trim: true)
    |> Enum.map(&count(&1, axis_only))
    |> Enum.sum()
  end

  defp count(block, axis_only) do
    trees =
      block
      |> String.split(~r/\r?\n/, trim: true)
      |> Enum.with_index()
      |> Enum.flat_map(fn {line, y} ->
        line |> String.graphemes() |> Enum.with_index()
        |> Enum.filter(fn {c, _} -> c == "#" end)
        |> Enum.map(fn {_, x} -> {x, y} end)
      end)

    set = MapSet.new(trees)

    total =
      for {x1, y1} <- trees, {x2, y2} <- trees, {x1, y1} != {x2, y2},
          dx = x2 - x1, dy = y2 - y1,
          not axis_only or dx == 0 or dy == 0,
          MapSet.member?(set, {x1 - dy, y1 + dx}),
          MapSet.member?(set, {x2 - dy, y2 + dx}),
          reduce: 0 do
        acc -> acc + 1
      end

    div(total, 4)
  end
end
