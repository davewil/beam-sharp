# Advent of Code 2026, Day 6 — Elixir comparison implementation.

defmodule Comp.Day06 do
  @turns [
    {1, 0, 0, 1},
    {1, 0, 0, -1},
    {-1, 0, 0, 1},
    {-1, 0, 0, -1},
    {0, 1, 1, 0},
    {0, 1, -1, 0},
    {0, -1, 1, 0},
    {0, -1, -1, 0}
  ]

  def part_one(path) do
    graph = wired(path)
    peel(graph, Map.keys(graph))
  end

  def part_two(path) do
    pinned_path = String.replace(path, "input.txt", "pins.txt")
    sides = pinned_path |> lines() |> Enum.map(&String.split(&1, "-"))

    pins =
      for [light, place] <- sides do
        [x, y] = String.split(place, ",")
        {String.to_integer(light), {String.to_integer(x), String.to_integer(y)}}
      end

    [asked] = for [light] <- sides, do: String.to_integer(light)
    coords = laid(wired(path))

    [{first_light, {want_x, want_y}} | _] = pins
    first_at = Map.fetch!(coords, first_light)

    [way] =
      @turns
      |> Enum.map(fn {a, b, c, d} ->
        {x, y} = move({a, b, c, d, 0, 0}, first_at)
        {a, b, c, d, want_x - x, want_y - y}
      end)
      |> Enum.filter(fn w ->
        Enum.all?(pins, fn {pl, place} -> move(w, Map.fetch!(coords, pl)) == place end)
      end)

    {rx, ry} = move(way, Map.fetch!(coords, asked))
    "#{rx},#{ry}"
  end

  defp lines(path), do: path |> File.read!() |> String.split("\n", trim: true)

  defp wired(path) do
    path
    |> lines()
    |> Enum.flat_map(fn line ->
      [light, others] = String.split(line, "-")
      a = String.to_integer(light)

      for other <- String.split(others, ","),
          b = String.to_integer(other),
          edge <- [{a, b}, {b, a}],
          do: edge
    end)
    |> Enum.uniq()
    |> Enum.reduce(%{}, fn {light, other}, acc ->
      Map.update(acc, light, [other], &[other | &1])
    end)
  end

  defp peel(_wired, [only]), do: only
  defp peel(_wired, []), do: raise("no_middle")

  defp peel(wired, lights) do
    left = MapSet.new(lights)

    next =
      Enum.filter(lights, fn light ->
        case Map.fetch!(wired, light) do
          [a, b, c, d] ->
            MapSet.member?(left, a) and MapSet.member?(left, b) and
              MapSet.member?(left, c) and MapSet.member?(left, d)

          _ ->
            false
        end
      end)

    peel(wired, next)
  end

  defp laid(wired) do
    [first | others] = for {light, [_, _]} <- wired, do: light
    d1 = far(wired, first)
    [nearest | _] = Enum.sort_by(others, &Map.fetch!(d1, &1))
    d2 = far(wired, nearest)
    side = Map.fetch!(d1, nearest)

    Map.new(d1, fn {light, s} ->
      o = Map.fetch!(d2, light)
      {light, {div(s + o - side, 2), div(s - o + side, 2)}}
    end)
  end

  defp far(wired, start), do: spread(wired, %{start => 0}, [start], 1)

  defp spread(_wired, dist, [], _wires), do: dist

  defp spread(wired, dist, edge, wires) do
    reached =
      for(light <- edge, other <- Map.fetch!(wired, light), do: other)
      |> Enum.uniq()
      |> Enum.reject(&Map.has_key?(dist, &1))

    dist2 = Enum.reduce(reached, dist, fn light, acc -> Map.put(acc, light, wires) end)
    spread(wired, dist2, reached, wires + 1)
  end

  defp move({a, b, c, d, right, down}, {row, col}) do
    {a * row + b * col + right, c * row + d * col + down}
  end
end
