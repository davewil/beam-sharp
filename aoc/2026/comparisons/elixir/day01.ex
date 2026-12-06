# Advent of Code 2026, Day 1 — Elixir comparison implementation.

defmodule Comp.Day01 do
  def part_one(path) do
    path |> ints() |> by_count() |> Enum.reverse() |> product_of_first_three()
  end

  def part_two(path) do
    path |> ints() |> by_count() |> product_of_first_three()
  end

  defp ints(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&String.to_integer/1)
  end

  defp by_count(ids) do
    ids
    |> Enum.frequencies()
    |> Map.to_list()
    |> Enum.sort_by(fn {id, count} -> {count, id} end)
  end

  defp product_of_first_three([{a, _}, {b, _}, {c, _} | _]), do: a * b * c
  defp product_of_first_three(_), do: raise("fewer_than_three_ids")
end
