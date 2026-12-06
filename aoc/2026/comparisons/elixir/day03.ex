# Advent of Code 2026, Day 3 — Elixir comparison implementation.

defmodule Comp.Day03 do
  def part_one(path) do
    path |> groups() |> Enum.map(&squares/1) |> Enum.sum()
  end

  def part_two(path) do
    path |> groups() |> Enum.map(&squares_turned/1) |> Enum.sum()
  end

  defp groups(path) do
    path
    |> File.read!()
    |> String.split("\n\n")
    |> Enum.map(&String.split(&1, "\n", trim: true))
    |> Enum.reject(&(&1 == []))
  end

  defp squares(rows) do
    row_cols = Enum.map(rows, &cols/1) |> Enum.with_index()
    trees = MapSet.new(for {cs, r} <- row_cols, c <- cs, do: {r, c})

    Enum.reduce(row_cols, 0, fn {cs, r}, acc ->
      Enum.reduce(cs, acc, fn a, acc2 ->
        Enum.reduce(cs, acc2, fn b, acc3 ->
          if b > a and MapSet.member?(trees, {r + b - a, a}) and
               MapSet.member?(trees, {r + b - a, b}) do
            acc3 + 1
          else
            acc3
          end
        end)
      end)
    end)
  end

  defp squares_turned(rows) do
    spots = for {row, r} <- Enum.with_index(rows), c <- cols(row), do: {r, c}
    trees = MapSet.new(spots)

    Enum.reduce(spots, 0, fn {r, c}, acc ->
      Enum.reduce(spots, acc, fn {r2, c2}, acc2 ->
        if c2 > c and r2 >= r do
          down = r2 - r
          across = c2 - c

          if MapSet.member?(trees, {r + across, c - down}) and
               MapSet.member?(trees, {r + down + across, c + across - down}) do
            acc2 + 1
          else
            acc2
          end
        else
          acc2
        end
      end)
    end)
  end

  defp cols(row) do
    for {true, c} <- Enum.with_index(marks(row)), do: c
  end

  defp marks(<<"#", rest::binary>>), do: [true | marks(rest)]
  defp marks(<<".", rest::binary>>), do: [false | marks(rest)]
  defp marks(""), do: []
  defp marks(_), do: raise("not_a_map_row")
end
