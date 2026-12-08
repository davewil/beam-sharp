defmodule Solution do
  @limit 9999

  def part1(path) do
    buttons = parse(path)

    {seen, _frontier} =
      Enum.reduce(1..3, {MapSet.new([0]), [0]}, fn _, {seen, frontier} ->
        step(seen, frontier, buttons, fn _old, new -> new end)
      end)

    Enum.sum(seen)
  end

  def part2(path) do
    buttons = parse(path)
    explore(MapSet.new([0]), [0], buttons) |> Enum.sum()
  end

  defp explore(seen, [], _buttons), do: seen

  defp explore(seen, frontier, buttons) do
    clamp = fn old, new -> if new > @limit, do: old, else: new end
    {seen, next} = step(seen, frontier, buttons, clamp)
    explore(seen, next, buttons)
  end

  # One breadth-first layer: returns all seen values and the newly found ones.
  defp step(seen, frontier, buttons, clamp) do
    next =
      for value <- frontier,
          button <- buttons,
          new = clamp.(value, press(button, value)),
          not MapSet.member?(seen, new),
          uniq: true,
          do: new

    {Enum.into(next, seen), next}
  end

  defp parse(path) do
    ~r/\[([^\]]*)\]/
    |> Regex.scan(File.read!(path), capture: :all_but_first)
    |> Enum.map(fn [label] -> parse_button(String.trim(label)) end)
  end

  defp parse_button("oct"), do: :oct
  defp parse_button("bksp"), do: :bksp
  defp parse_button("*" <> a), do: {:mul, String.to_integer(a)}
  defp parse_button("/" <> a), do: {:div, String.to_integer(a)}

  defp parse_button(label) do
    case String.split(label, "->") do
      [a, b] -> {:replace, a, b}
      [a] -> {:append, digits!(a)}
    end
  end

  # Validates that the label is numeric while keeping its digits as text.
  defp digits!(text) do
    _ = String.to_integer(text)
    text
  end

  defp press({:append, a}, 0), do: String.to_integer(a)
  defp press({:append, a}, v), do: String.to_integer(Integer.to_string(v) <> a)
  defp press({:mul, a}, v), do: v * a
  defp press({:div, a}, v), do: Integer.floor_div(v, a)

  defp press({:replace, a, b}, v) do
    v |> Integer.to_string() |> String.replace(a, b) |> String.to_integer()
  end

  defp press(:oct, v), do: v |> Integer.to_string(8) |> String.to_integer()
  defp press(:bksp, v), do: div(v, 10)
end
