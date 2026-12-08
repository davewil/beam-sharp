defmodule Solution do
  def part1(path) do
    path |> lines() |> Enum.map(&shortest_period/1) |> Enum.sum()
  end

  def part2(path) do
    path |> lines() |> Enum.join() |> shortest_period()
  end

  defp lines(path) do
    path |> File.read!() |> String.split()
  end

  # The smallest p such that all known colors sharing an index mod p agree.
  defp shortest_period(barcode) do
    known =
      for {color, index} <- Enum.with_index(:binary.bin_to_list(barcode)),
          color != ??,
          do: {index, color}

    Enum.find(1..byte_size(barcode), &fits?(known, &1, %{}))
  end

  defp fits?([], _period, _slots), do: true

  defp fits?([{index, color} | rest], period, slots) do
    slot = rem(index, period)

    case slots do
      %{^slot => ^color} -> fits?(rest, period, slots)
      %{^slot => _other} -> false
      _ -> fits?(rest, period, Map.put(slots, slot, color))
    end
  end
end
