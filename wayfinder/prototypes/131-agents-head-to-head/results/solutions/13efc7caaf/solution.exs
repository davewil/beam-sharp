defmodule Solution do
  def parse(path) do
    Regex.scan(~r/\[([^\]]*)\]/, File.read!(path), capture: :all_but_first)
    |> Enum.map(fn [s] ->
      cond do
        s == "oct" -> :oct
        s == "bksp" -> :bksp
        String.starts_with?(s, "*") -> {:mul, String.to_integer(String.trim_leading(s, "*"))}
        String.starts_with?(s, "/") -> {:div, String.to_integer(String.trim_leading(s, "/"))}
        String.contains?(s, "->") ->
          [a, b] = String.split(s, "->")
          {:rep, a, b}
        true -> {:app, s}
      end
    end)
  end

  def apply_btn(:oct, v), do: String.to_integer(Integer.to_string(v, 8))
  def apply_btn(:bksp, v), do: div(v, 10)
  def apply_btn({:mul, a}, v), do: v * a
  def apply_btn({:div, a}, v), do: div(v, a)
  def apply_btn({:rep, a, b}, v),
    do: v |> Integer.to_string() |> String.replace(a, b) |> String.to_integer()
  def apply_btn({:app, a}, 0), do: String.to_integer(a)
  def apply_btn({:app, a}, v), do: String.to_integer(Integer.to_string(v) <> a)

  def part1(path) do
    btns = parse(path)

    1..3
    |> Enum.reduce({MapSet.new([0]), MapSet.new([0])}, fn _, {seen, frontier} ->
      next = for v <- frontier, b <- btns, into: MapSet.new(), do: apply_btn(b, v)
      {MapSet.union(seen, next), next}
    end)
    |> elem(0)
    |> Enum.sum()
  end

  def part2(path) do
    btns = parse(path)
    go(btns, [0], MapSet.new([0])) |> Enum.sum()
  end

  defp go(_btns, [], seen), do: seen

  defp go(btns, [v | rest], seen) do
    {stack, seen} =
      Enum.reduce(btns, {rest, seen}, fn b, {st, sn} ->
        n = apply_btn(b, v)
        if n > 9999 or MapSet.member?(sn, n), do: {st, sn}, else: {[n | st], MapSet.put(sn, n)}
      end)

    go(btns, stack, seen)
  end
end
