defmodule Solution do
  @colors %{?r => 0, ?o => 1, ?y => 2, ?g => 3, ?b => 4, ?v => 5}

  # The whole file is one program; whitespace is ignored.
  def part1(path) do
    path
    |> read_program()
    |> Enum.reduce({0, 0}, fn color, {position, total} ->
      {color, total + distance(position, color)}
    end)
    |> elem(1)
  end

  def part2(path) do
    path
    |> read_program()
    |> Enum.frequencies()
    |> travel(0, 0)
  end

  defp travel(counts, _position, total) when map_size(counts) == 0, do: total

  defp travel(counts, position, total) do
    color = counts |> Map.keys() |> Enum.max_by(&distance(position, &1))

    remaining =
      case Map.fetch!(counts, color) do
        1 -> Map.delete(counts, color)
        n -> Map.put(counts, color, n - 1)
      end

    travel(remaining, color, total + distance(position, color))
  end

  # Distance to the very next waypoint of the color, always 1..6.
  defp distance(from, to), do: Integer.mod(to - from - 1, 6) + 1

  defp read_program(path) do
    for <<char <- File.read!(path)>>, char not in ~c" \t\r\n" do
      Map.fetch!(@colors, char)
    end
  end
end
