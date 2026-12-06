defmodule Solution do
  def part1(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&period(String.trim(&1)))
    |> Enum.sum()
  end

  def part2(path) do
    path |> File.read!() |> String.replace(~r/\s/, "") |> period()
  end

  defp period(""), do: 0

  defp period(s) do
    b = s |> :binary.bin_to_list() |> List.to_tuple()
    n = tuple_size(b)
    Enum.find(1..n, fn p -> ok?(b, n, p) end)
  end

  defp ok?(b, n, p), do: check(b, n, p, 0, %{})

  defp check(_b, n, _p, i, _m) when i >= n, do: true

  defp check(b, n, p, i, m) do
    c = elem(b, i)

    if c == ?? do
      check(b, n, p, i + 1, m)
    else
      r = rem(i, p)

      case m do
        %{^r => ^c} -> check(b, n, p, i + 1, m)
        %{^r => _} -> false
        _ -> check(b, n, p, i + 1, Map.put(m, r, c))
      end
    end
  end
end
