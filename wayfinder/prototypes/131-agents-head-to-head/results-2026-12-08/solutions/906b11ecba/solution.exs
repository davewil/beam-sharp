defmodule Solution do
  import Bitwise

  # Blank lines separate independent maps (as in the example files); counts are summed.
  def part1(path), do: solve(path, fn _side -> [0] end)
  def part2(path), do: solve(path, fn side -> 0..(side - 1)//1 end)

  defp solve(path, tilts) do
    path
    |> File.read!()
    |> String.replace("\r", "")
    |> String.split(~r/\n[ \t]*\n/, trim: true)
    |> Enum.map(&count_map(&1, tilts))
    |> Enum.sum()
  end

  defp count_map(text, tilts) do
    lines = String.split(text)
    height = length(lines)
    width = lines |> Enum.map(&byte_size/1) |> Enum.max(fn -> 0 end)
    side = min(width, height)
    rows = lines |> Enum.map(&to_mask/1) |> List.to_tuple()

    # Each square has exactly one edge vector (a, b) with a > 0 and b >= 0.
    # Its bounding box has side a + b.
    Enum.sum(
      for b <- tilts.(side), a <- 1..(side - 1 - b)//1, y <- 0..(height - 1 - a - b)//1 do
        # Bit x is set when all four corners are trees:
        # (x, y), (x+a, y+b), (x-b, y+a), (x+a-b, y+a+b)
        elem(rows, y)
        |> band(elem(rows, y + b) >>> a)
        |> band(elem(rows, y + a) <<< b)
        |> band(elem(rows, y + a + b) >>> (a - b))
        |> popcount(0)
      end
    )
  end

  # Bit x of the mask corresponds to column x.
  defp to_mask(line) do
    line
    |> String.to_charlist()
    |> Enum.reverse()
    |> Enum.reduce(0, fn char, mask -> mask <<< 1 ||| if(char == ?#, do: 1, else: 0) end)
  end

  defp popcount(0, count), do: count
  defp popcount(n, count), do: popcount(n &&& n - 1, count + 1)
end
