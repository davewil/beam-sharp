defmodule Solution do
  @colors ~c"roygbv"

  # Each non-blank line is a program starting at red. The real input is a single
  # program; the example files hold several, whose distances are summed.
  def part1(path), do: solve(path, &travel/1)

  def part2(path), do: solve(path, &greedy/1)

  defp solve(path, fun) do
    path
    |> File.read!()
    |> String.split()
    |> Enum.map(fn line ->
      line |> String.to_charlist() |> Enum.map(&index/1) |> fun.()
    end)
    |> Enum.sum()
  end

  defp index(char), do: Enum.find_index(@colors, &(&1 == char)) || raise("bad color #{[char]}")

  # Distance from position to the next waypoint of the color, always 1..6.
  defp distance(pos, color), do: Integer.mod(color - pos - 1, 6) + 1

  defp travel(program) do
    program
    |> Enum.reduce({0, 0}, fn color, {pos, total} ->
      {color, total + distance(pos, color)}
    end)
    |> elem(1)
  end

  defp greedy(program), do: greedy(Enum.frequencies(program), 0, 0)

  defp greedy(counts, _pos, total) when map_size(counts) == 0, do: total

  defp greedy(counts, pos, total) do
    color = counts |> Map.keys() |> Enum.max_by(&distance(pos, &1))

    rest =
      case counts do
        %{^color => 1} -> Map.delete(counts, color)
        %{^color => n} -> %{counts | color => n - 1}
      end

    greedy(rest, color, total + distance(pos, color))
  end
end
