defmodule Solution do
  defp counts(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&(&1 |> String.trim() |> String.to_integer()))
    |> Enum.frequencies()
    |> Enum.to_list()
  end

  defp product(list), do: list |> Enum.map(&elem(&1, 0)) |> Enum.product()

  def part1(path) do
    counts(path) |> Enum.sort_by(&elem(&1, 1), :desc) |> Enum.take(3) |> product()
  end

  def part2(path) do
    counts(path) |> Enum.sort_by(&elem(&1, 1), :asc) |> Enum.take(3) |> product()
  end
end
