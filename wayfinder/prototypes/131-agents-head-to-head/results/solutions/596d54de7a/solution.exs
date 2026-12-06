defmodule Solution do
  def parse(path) do
    Regex.scan(~r/\[([^\]]*)\]/, File.read!(path), capture: :all_but_first)
    |> Enum.map(fn [s] -> button(s) end)
  end

  defp button("oct"), do: fn v -> v |> Integer.to_string(8) |> String.to_integer() end
  defp button("bksp"), do: fn v -> div(v, 10) end
  defp button("*" <> a), do: (fn n -> fn v -> v * n end end).(String.to_integer(a))
  defp button("/" <> a), do: (fn n -> fn v -> div(v, n) end end).(String.to_integer(a))

  defp button(s) do
    case String.split(s, "->") do
      [a, b] ->
        fn v -> v |> Integer.to_string() |> String.replace(a, b) |> String.to_integer() end

      [a] ->
        fn v -> if v == 0, do: String.to_integer(a), else: String.to_integer(Integer.to_string(v) <> a) end
    end
  end

  defp step(set, btns, limit) do
    for v <- set, b <- btns, reduce: set do
      acc ->
        n = b.(v)
        if limit != nil and n > limit, do: acc, else: MapSet.put(acc, n)
    end
  end

  def part1(path) do
    btns = parse(path)
    s = Enum.reduce(1..3, MapSet.new([0]), fn _, s -> step(s, btns, nil) end)
    Enum.sum(s)
  end

  def part2(path) do
    btns = parse(path)
    loop(MapSet.new([0]), btns)
  end

  defp loop(s, btns) do
    n = step(s, btns, 9999)
    if MapSet.size(n) == MapSet.size(s), do: Enum.sum(s), else: loop(n, btns)
  end
end
