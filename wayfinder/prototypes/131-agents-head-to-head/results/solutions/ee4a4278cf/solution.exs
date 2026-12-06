defmodule Solution do
  def part1(path) do
    path |> File.read!() |> String.split("\n", trim: true)
    |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))
    |> Enum.map(&period/1) |> Enum.sum()
  end

  def part2(path) do
    s = path |> File.read!() |> String.replace(~r/\s+/, "")
    period(s)
  end

  def period(s) do
    t = s |> :binary.bin_to_list() |> List.to_tuple()
    n = tuple_size(t)
    if n == 0, do: 0, else: Enum.find(1..n, &ok?(t, n, &1))
  end

  defp ok?(t, n, p) do
    try do
      Enum.reduce(0..(n - 1), %{}, fn i, m ->
        c = elem(t, i)
        if c == ?? do
          m
        else
          k = rem(i, p)
          case m do
            %{^k => ^c} -> m
            %{^k => _} -> throw(:bad)
            _ -> Map.put(m, k, c)
          end
        end
      end)
      true
    catch
      :bad -> false
    end
  end
end
