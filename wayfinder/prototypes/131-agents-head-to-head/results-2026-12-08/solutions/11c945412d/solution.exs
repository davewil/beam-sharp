defmodule Solution do
  def part1(path) do
    path |> lines() |> Enum.map(&period/1) |> Enum.sum()
  end

  def part2(path) do
    path |> lines() |> Enum.join() |> period()
  end

  defp lines(path) do
    path |> File.read!() |> String.split()
  end

  # Smallest p such that all known colors in each residue class mod p agree.
  defp period(barcode) do
    known =
      for {c, i} <- Enum.with_index(String.to_charlist(barcode)), c != ??, do: {i, c}

    Enum.find(1..byte_size(barcode)//1, &fits?(known, &1, %{}))
  end

  defp fits?([], _p, _seen), do: true

  defp fits?([{i, c} | rest], p, seen) do
    r = rem(i, p)

    case seen do
      %{^r => ^c} -> fits?(rest, p, seen)
      %{^r => _} -> false
      _ -> fits?(rest, p, Map.put(seen, r, c))
    end
  end
end
