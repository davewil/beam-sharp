defmodule Solution do
  def parse(path) do
    Regex.scan(~r/\[([^\]]*)\]/, File.read!(path), capture: :all_but_first)
    |> Enum.map(fn [b] ->
      cond do
        b == "oct" -> :oct
        b == "bksp" -> :bksp
        String.contains?(b, "->") ->
          [a, c] = String.split(b, "->")
          {:rep, a, c}
        String.starts_with?(b, "*") -> {:mul, String.to_integer(String.slice(b, 1..-1//1))}
        String.starts_with?(b, "/") -> {:div, String.to_integer(String.slice(b, 1..-1//1))}
        true -> {:app, b}
      end
    end)
  end

  def apply_btn(:oct, v), do: v |> Integer.to_string(8) |> String.to_integer()
  def apply_btn(:bksp, v), do: div(v, 10)
  def apply_btn({:rep, a, c}, v), do: v |> Integer.to_string() |> String.replace(a, c) |> String.to_integer()
  def apply_btn({:mul, n}, v), do: v * n
  def apply_btn({:div, n}, v), do: div(v, n)
  def apply_btn({:app, a}, 0), do: String.to_integer(a)
  def apply_btn({:app, a}, v), do: String.to_integer(Integer.to_string(v) <> a)

  # Buttons that would exceed the limit do nothing (value stays v).
  defp step(btns, v, limit) do
    for b <- btns do
      n = apply_btn(b, v)
      if limit != nil and n >= limit, do: v, else: n
    end
  end

  def part1(path) do
    btns = parse(path)

    1..3
    |> Enum.reduce({MapSet.new([0]), MapSet.new([0])}, fn _, {seen, front} ->
      nf = for v <- front, n <- step(btns, v, nil), into: MapSet.new(), do: n
      {MapSet.union(seen, nf), nf}
    end)
    |> elem(0)
    |> Enum.sum()
  end

  def part2(path) do
    btns = parse(path)
    loop(btns, MapSet.new([0]), [0]) |> Enum.sum()
  end

  defp loop(_, seen, []), do: seen

  defp loop(btns, seen, front) do
    new =
      for v <- front, n <- step(btns, v, 10000), not MapSet.member?(seen, n), uniq: true, do: n

    loop(btns, MapSet.union(seen, MapSet.new(new)), new)
  end
end
