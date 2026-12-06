# Advent of Code 2026, Day 2 — Elixir comparison implementation.

defmodule Comp.Day02 do
  def part_one(path) do
    path
    |> lines()
    |> Enum.map(fn line -> line |> colours() |> walk(0, 0) end)
    |> Enum.sum()
  end

  def part_two(path) do
    path
    |> lines()
    |> Enum.map(fn line -> line |> colours() |> best_order() |> walk(0, 0) end)
    |> Enum.sum()
  end

  defp lines(path) do
    path |> File.read!() |> String.split("\n", trim: true)
  end

  defp colours(<<"r", rest::binary>>), do: [0 | colours(rest)]
  defp colours(<<"o", rest::binary>>), do: [1 | colours(rest)]
  defp colours(<<"y", rest::binary>>), do: [2 | colours(rest)]
  defp colours(<<"g", rest::binary>>), do: [3 | colours(rest)]
  defp colours(<<"b", rest::binary>>), do: [4 | colours(rest)]
  defp colours(<<"v", rest::binary>>), do: [5 | colours(rest)]
  defp colours(""), do: []
  defp colours(_), do: raise("not_a_colour")

  defp walk([to | rest], at, total), do: walk(rest, to, total + rem(to - at + 5, 6) + 1)
  defp walk([], _at, total), do: total

  defp best_order(cs), do: Enum.sort_by(cs, &rem(6 - &1, 6))
end
