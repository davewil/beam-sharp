defmodule Solution do
  # Product of the three IDs that appear most often.
  def part1(path), do: product_of_three(path, :desc)

  # Product of the three IDs that appear least often.
  def part2(path), do: product_of_three(path, :asc)

  defp product_of_three(path, order) do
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
