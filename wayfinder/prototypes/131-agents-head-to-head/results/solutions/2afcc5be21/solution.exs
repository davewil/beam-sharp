defmodule Solution do
  def part1(path), do: path |> lines() |> Enum.map(&min_period/1) |> Enum.sum()
  def part2(path), do: path |> lines() |> Enum.join() |> min_period()

  defp lines(path),
    do: path |> File.read!() |> String.split("\n", trim: true) |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

  def min_period(s) do
    n = byte_size(s)
    chars = s |> :binary.bin_to_list() |> Enum.with_index()
    Enum.find(1..max(n, 1), fn p -> ok?(chars, p) end)
  end

  defp ok?(chars, p) do
    Enum.reduce_while(chars, %{}, fn
      {?? , _}, m -> {:cont, m}
      {c, i}, m ->
        r = rem(i, p)
        case m do
          %{^r => ^c} -> {:cont, m}
          %{^r => _} -> {:halt, :bad}
          _ -> {:cont, Map.put(m, r, c)}
        end
    end) != :bad
  end
end
