# Advent of Code 2026, Day 4 — Elixir comparison implementation.

defmodule Comp.Day04 do
  def part_one(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(fn line -> shortest(readable(line), 1) end)
    |> Enum.sum()
  end

  def part_two(path) do
    path |> File.read!() |> readable() |> shortest(1)
  end

  defp shortest(items, count) do
    asked = MapSet.size(MapSet.new(items, fn {at, colour} -> {rem(at, count), colour} end))
    used = MapSet.size(MapSet.new(items, fn {at, _} -> rem(at, count) end))

    if asked == used do
      count
    else
      shortest(items, count + 1)
    end
  end

  defp readable(barcode) do
    for {colour, at} <- Enum.with_index(marks(barcode)), colour >= 0, do: {at, colour}
  end

  defp marks(<<"?", rest::binary>>), do: [-1 | marks(rest)]
  defp marks(<<"\n", rest::binary>>), do: marks(rest)
  defp marks(<<"r", rest::binary>>), do: [0 | marks(rest)]
  defp marks(<<"o", rest::binary>>), do: [1 | marks(rest)]
  defp marks(<<"y", rest::binary>>), do: [2 | marks(rest)]
  defp marks(<<"g", rest::binary>>), do: [3 | marks(rest)]
  defp marks(<<"b", rest::binary>>), do: [4 | marks(rest)]
  defp marks(<<"v", rest::binary>>), do: [5 | marks(rest)]
  defp marks(""), do: []
  defp marks(_), do: raise("not_a_barcode")
end
