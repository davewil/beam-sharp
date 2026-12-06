# Advent of Code 2026, Day 5 — Elixir comparison implementation.

defmodule Comp.Day05 do
  def part_one(path) do
    buttons = buttons(path)
    within(buttons, [0], 3) |> Enum.uniq() |> Enum.sum()
  end

  def part_two(path) do
    buttons = buttons(path)
    every(buttons, MapSet.new([0]), [0]) |> Enum.sum()
  end

  defp within(_buttons, shown, 0), do: shown

  defp within(buttons, shown, left) do
    next =
      for(n <- shown, b <- buttons, do: press(n, b))
      |> Enum.uniq()

    shown ++ within(buttons, next, left - 1)
  end

  defp every(_buttons, seen, []), do: seen

  defp every(buttons, seen, fresh) do
    reached =
      for n <- fresh, b <- buttons do
        p = press(n, b)
        if p > 9999, do: n, else: p
      end

    next_fresh =
      reached
      |> Enum.uniq()
      |> Enum.reject(&MapSet.member?(seen, &1))

    every(buttons, MapSet.union(seen, MapSet.new(next_fresh)), next_fresh)
  end

  defp press(0, {:append, digits}), do: String.to_integer(digits)
  defp press(shown, {:append, digits}), do: String.to_integer("#{shown}#{digits}")
  defp press(shown, {:times, by}), do: shown * by
  defp press(shown, {:over, by}), do: div(shown, by)
  defp press(shown, {:swap, old, new}), do: String.to_integer(String.replace("#{shown}", old, new))
  defp press(shown, :oct), do: octal(shown)
  defp press(shown, :bksp), do: div(shown, 10)

  defp octal(n) when n < 8, do: n
  defp octal(n), do: octal(div(n, 8)) * 10 + rem(n, 8)

  defp buttons(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.flat_map(&String.split(&1, " "))
    |> Enum.map(&parse_button/1)
  end

  defp parse_button(written) do
    name = written |> String.replace("[", "") |> String.replace("]", "")

    case name do
      "oct" -> :oct
      "bksp" -> :bksp
      <<"*", by::binary>> -> {:times, String.to_integer(by)}
      <<"/", by::binary>> -> {:over, String.to_integer(by)}
      other ->
        case String.split(other, "->") do
          [old, new] -> {:swap, old, new}
          [digits] -> {:append, digits}
          _ -> raise("not_a_button")
        end
    end
  end
end
