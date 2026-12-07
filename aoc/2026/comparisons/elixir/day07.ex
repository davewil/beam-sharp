# Advent of Code 2026, Day 7 — Elixir comparison implementation.
#
# The same method as the B# solution: every line is an equation over the
# places it names, and all of them are solved together by Gauss-Jordan
# elimination in whole numbers. A row is kept for the head of `Map.keys/1`,
# which is the name B# keeps it for, since both run on the same BEAM maps.

defmodule Comp.Day07 do
  def part_one(path), do: path |> lines() |> find("SHOVEL") |> written()
  def part_two(path), do: path |> lines() |> find("X") |> written()

  defp lines(path), do: path |> File.read!() |> String.split("\n", trim: true)

  defp written({x, y}), do: "#{x},#{y}"

  defp find(lines, name) do
    kept =
      lines
      |> Enum.map(&read(String.split(&1, " ")))
      |> Enum.reduce(%{}, &enter/2)

    case Map.fetch(kept, name) do
      {:ok, {c, x, y}} when map_size(c) == 1 ->
        k = Map.fetch!(c, name)
        {whole(x, k), whole(y, k)}

      _ ->
        raise "cannot_place #{name}"
    end
  end

  defp whole(k, c) when rem(k, c) == 0, do: div(k, c)
  defp whole(k, c), do: raise("not_whole #{k}/#{c}")

  # ------------------------------------------------------------ solving

  defp enter(row, kept), do: keep(kept, reduced(kept, row))

  defp reduced(kept, {c, _, _} = row) do
    case for(n <- Map.keys(c), Map.has_key?(kept, n), do: n) do
      [] -> row
      [n | _] -> reduced(kept, cancel(row, Map.fetch!(kept, n), n))
    end
  end

  defp keep(kept, {c, x, y} = row) do
    case Map.keys(c) do
      [n | _] ->
        kept
        |> Map.new(fn {k, r} -> {k, clear(r, row, n)} end)
        |> Map.put(n, row)

      [] when x == 0 and y == 0 ->
        kept

      [] ->
        raise "contradiction #{x},#{y}"
    end
  end

  defp clear({c, _, _} = r, by, n) when is_map_key(c, n), do: cancel(r, by, n)
  defp clear(r, _, _), do: r

  # `row` with `n` taken out of it by `by`, in whole numbers: a·row − b·by.
  defp cancel({rc, rx, ry}, {sc, sx, sy}, n) do
    a = Map.fetch!(sc, n)
    b = Map.fetch!(rc, n)

    coeffs =
      Map.merge(rc, sc)
      |> Map.keys()
      |> Enum.reduce(%{}, fn k, acc ->
        case a * Map.get(rc, k, 0) - b * Map.get(sc, k, 0) do
          0 -> acc
          v -> Map.put(acc, k, v)
        end
      end)

    simplest({coeffs, a * rx - b * sx, a * ry - b * sy})
  end

  defp simplest({c, x, y} = row) do
    case Enum.reduce([x, y | Map.values(c)], 0, &Integer.gcd/2) do
      0 -> row
      g -> {Map.new(c, fn {k, v} -> {k, div(v, g)} end), div(x, g), div(y, g)}
    end
  end

  # ------------------------------------------------------------ reading

  defp read([name, "is", "at", place]), do: equation([{name, 1}], numbers(place))

  defp read([name, "is", "between", a, "and", b]),
    do: equation([{name, 2}, {a, -1}, {b, -1}], {0, 0})

  defp read([name, "is", offset, "from", other]),
    do: equation([{name, 1}, {other, -1}], numbers(offset))

  defp read(_), do: raise("not_an_instruction")

  defp equation(terms, {x, y}) do
    coeffs =
      terms
      |> Enum.reduce(%{}, fn {n, c}, acc -> Map.update(acc, n, c, &(&1 + c)) end)
      |> Map.reject(fn {_, c} -> c == 0 end)

    {coeffs, x, y}
  end

  defp numbers(text) do
    case String.split(text, ",") do
      [x, y] -> {String.to_integer(x), String.to_integer(y)}
      _ -> raise "not_two_numbers"
    end
  end
end
