defmodule Solution do
  defp freqs(path) do
    path
    |> File.read!()
    |> String.split(~r/\s+/, trim: true)
    |> Enum.map(&String.to_integer/1)
    |> Enum.frequencies()
    |> Enum.sort_by(fn {_id, c} -> c end)
  end

  defp product(list), do: list |> Enum.map(&elem(&1, 0)) |> Enum.product()

  def part1(path), do: path |> freqs() |> Enum.take(-3) |> product()
  def part2(path), do: path |> freqs() |> Enum.take(3) |> product()
end
