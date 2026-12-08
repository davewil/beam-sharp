defmodule Solution do
  def part1(path) do
    path |> lines() |> Enum.map(&shortest/1) |> Enum.sum()
  end

  def part2(path) do
    path |> lines() |> Enum.join() |> shortest()
  end

  defp lines(path) do
    path |> File.read!() |> String.split()
  end

  # Smallest period p such that all known colors sharing a residue mod p agree.
  # The full length always works.
  defp shortest(code) do
    known =
      for {c, i} <- Enum.with_index(:binary.bin_to_list(code)), c != ??, do: {i, c}

    Enum.find(1..byte_size(code), &fits?(known, &1, %{}))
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
