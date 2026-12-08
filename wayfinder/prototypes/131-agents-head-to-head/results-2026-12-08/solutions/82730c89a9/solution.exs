defmodule Solution do
  # Each square has exactly one edge whose vector (dx, dy) has dx > 0 and
  # dy >= 0, so counting from that edge counts every square exactly once.
  # Grid-aligned squares are those where that edge has dy == 0.

  def part1(path), do: solve(path, fn dy -> dy == 0 end)

  def part2(path), do: solve(path, fn dy -> dy >= 0 end)

  # The example files hold several independent maps separated by blank lines;
  # their counts are summed. A single map is just one block.
  defp solve(path, allowed?) do
    path
    |> File.read!()
    |> String.replace("\r", "")
    |> String.split(~r/\n\s*\n/, trim: true)
    |> Enum.map(&count(&1, allowed?))
    |> Enum.sum()
  end

  defp count(block, allowed?) do
    trees =
      for {line, y} <- block |> String.split("\n", trim: true) |> Enum.with_index(),
          {?#, x} <- line |> String.to_charlist() |> Enum.with_index(),
          do: {x, y}

    set = MapSet.new(trees)

    Enum.reduce(trees, 0, fn {x, y}, total ->
      Enum.reduce(trees, total, fn {qx, qy}, acc ->
        dx = qx - x
        dy = qy - y

        if dx > 0 and dy >= 0 and allowed?.(dy) and
             MapSet.member?(set, {qx - dy, qy + dx}) and
             MapSet.member?(set, {x - dy, y + dx}) do
          acc + 1
        else
          acc
        end
      end)
    end)
  end
end
