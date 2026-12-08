defmodule Solution do
  # Blank lines separate independent maps (as in the example files);
  # a file with a single map is just the one-block case.
  def part1(path), do: solve(path, &aligned/1)
  def part2(path), do: solve(path, &rotated/1)

  defp solve(path, count) do
    path
    |> File.read!()
    |> String.replace("\r", "")
    |> String.split(~r/\n[ \t]*\n/, trim: true)
    |> Enum.map(fn block -> block |> parse() |> count.() end)
    |> Enum.sum()
  end

  defp parse(block) do
    for {line, y} <- block |> String.split("\n", trim: true) |> Enum.with_index(),
        {?#, x} <- line |> String.trim() |> String.to_charlist() |> Enum.with_index() do
      {x, y}
    end
  end

  # Integer key; coordinates outside the map never collide with a tree.
  defp key(x, y), do: y * 1_000_000 + x

  defp set(trees), do: Map.new(trees, fn {x, y} -> {key(x, y), true} end)

  # Each square is counted once, from its top-left corner.
  defp aligned(trees) do
    set = set(trees)
    max_y = trees |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 0 end)

    trees
    |> Enum.map(fn {x, y} -> sizes(set, x, y, 1, max_y - y, 0) end)
    |> Enum.sum()
  end

  defp sizes(_set, _x, _y, s, limit, acc) when s > limit, do: acc

  defp sizes(set, x, y, s, limit, acc) do
    found =
      is_map_key(set, key(x + s, y)) and is_map_key(set, key(x, y + s)) and
        is_map_key(set, key(x + s, y + s))

    sizes(set, x, y, s + 1, limit, if(found, do: acc + 1, else: acc))
  end

  # Every square has exactly one directed edge (dx > 0, dy >= 0) when walked
  # with the turn (dx, dy) -> (-dy, dx), so each is counted once.
  defp rotated(trees) do
    set = set(trees)

    trees
    |> Task.async_stream(fn {x, y} -> edges(trees, set, x, y, 0) end,
      ordered: false,
      timeout: :infinity
    )
    |> Enum.reduce(0, fn {:ok, n}, acc -> acc + n end)
  end

  defp edges([], _set, _x, _y, acc), do: acc

  defp edges([{bx, by} | rest], set, x, y, acc) when bx > x and by >= y do
    dx = bx - x
    dy = by - y

    found =
      is_map_key(set, key(bx - dy, by + dx)) and is_map_key(set, key(x - dy, y + dx))

    edges(rest, set, x, y, if(found, do: acc + 1, else: acc))
  end

  defp edges([_ | rest], set, x, y, acc), do: edges(rest, set, x, y, acc)
end
