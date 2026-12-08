defmodule Solution do
  @colors ~c"roygbv"

  # The input is a single program; surrounding whitespace and line breaks are ignored.
  def part1(path) do
    path
    |> program()
    |> Enum.reduce({0, 0}, fn color, {pos, total} ->
      {color, total + distance(pos, color)}
    end)
    |> elem(1)
  end

  def part2(path) do
    path
    |> program()
    |> Enum.frequencies()
    |> greedy(0, 0)
  end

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

  # Colors are indices 0..5; staying on the same color means a full cycle of 6.
  defp distance(from, to), do: Integer.mod(to - from - 1, 6) + 1

  defp program(path) do
    for <<char <- File.read!(path)>>, char not in ~c" \t\r\n" do
      Enum.find_index(@colors, &(&1 == char)) ||
        raise ArgumentError, "unexpected character: #{inspect(<<char>>)}"
    end
  end
end
