defmodule Solution do
  def part1(path), do: solve(path, true)
  def part2(path), do: solve(path, false)

  defp solve(path, axis_only) do
    File.read!(path)
    |> String.split(~r/\R\s*\R/, trim: true)
    |> Enum.map(&count(&1, axis_only))
    |> Enum.sum()
  end

  defp count(block, axis_only) do
    rows = block |> String.split(~r/\R/, trim: true) |> Enum.map(&String.trim/1)

    trees =
      for {row, y} <- Enum.with_index(rows),
          {c, x} <- Enum.with_index(String.graphemes(row)),
          c == "#",
          into: MapSet.new(),
          do: {x, y}

    n = max(length(rows), rows |> Enum.map(&String.length/1) |> Enum.max(fn -> 0 end))
    bs = if axis_only, do: [0], else: Enum.to_list(0..n)

    for {x, y} <- trees,
        a <- 1..n,
        b <- bs,
        MapSet.member?(trees, {x + a, y + b}),
        MapSet.member?(trees, {x + a - b, y + b + a}),
        MapSet.member?(trees, {x - b, y + a}),
        reduce: 0 do
      acc -> acc + 1
    end
  end
end
