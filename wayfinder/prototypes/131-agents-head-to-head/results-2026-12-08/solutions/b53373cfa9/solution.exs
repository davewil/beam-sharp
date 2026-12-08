defmodule Solution do
  @max_display 9999

  def part1(path) do
    buttons = parse(path)

    1..3
    |> Enum.reduce(MapSet.new([0]), fn _, seen ->
      next = for v <- seen, b <- buttons, into: MapSet.new(), do: press(b, v)
      MapSet.union(seen, next)
    end)
    |> Enum.sum()
  end

  def part2(path) do
    explore([0], MapSet.new([0]), parse(path))
    |> Enum.sum()
  end

  # Search until no new values appear; there are at most 10_000 of them.
  defp explore([], seen, _buttons), do: seen

  defp explore([v | rest], seen, buttons) do
    {queue, seen} =
      Enum.reduce(buttons, {rest, seen}, fn b, {queue, seen} ->
        n = press(b, v)

        # An overflowing press does nothing.
        if n > @max_display or MapSet.member?(seen, n),
          do: {queue, seen},
          else: {[n | queue], MapSet.put(seen, n)}
      end)

    explore(queue, seen, buttons)
  end

  defp parse(path) do
    ~r/\[([^\]]*)\]/
    |> Regex.scan(File.read!(path), capture: :all_but_first)
    |> Enum.map(fn [label] -> button(String.trim(label)) end)
  end

  defp button("oct"), do: :oct
  defp button("bksp"), do: :bksp
  defp button("*" <> a), do: {:mul, String.to_integer(a)}
  defp button("/" <> a), do: {:div, String.to_integer(a)}

  defp button(label) do
    case String.split(label, "->") do
      [a, b] -> {:replace, digits!(a), digits!(b)}
      [a] -> {:append, digits!(a)}
    end
  end

  # Keeps the text form (leading zeros matter for matching), but validates it.
  defp digits!(text) do
    true = text =~ ~r/\A\d+\z/
    text
  end

  defp press(:oct, v), do: v |> Integer.to_string(8) |> String.to_integer()
  defp press(:bksp, v), do: div(v, 10)
  defp press({:mul, a}, v), do: v * a
  defp press({:div, a}, v), do: div(v, a)
  # A displayed 0 is replaced by A, which parsing "0A" as an integer also does.
  defp press({:append, a}, v), do: String.to_integer(Integer.to_string(v) <> a)

  defp press({:replace, a, b}, v) do
    v |> Integer.to_string() |> String.replace(a, b) |> String.to_integer()
  end
end
