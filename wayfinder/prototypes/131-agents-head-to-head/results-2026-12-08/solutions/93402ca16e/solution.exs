defmodule Solution do
  def part1(path), do: solve(path, :desc)

  def part2(path), do: solve(path, :asc)

  # Multiplies the three IDs at the front of the list when ordered by frequency.
  defp solve(path, order) do
    path
    |> File.read!()
    |> String.split()
    |> Enum.map(&String.to_integer/1)
    |> Enum.frequencies()
    |> Enum.sort_by(fn {_id, count} -> count end, order)
    |> Enum.take(3)
    |> Enum.product_by(fn {id, _count} -> id end)
  end
end
