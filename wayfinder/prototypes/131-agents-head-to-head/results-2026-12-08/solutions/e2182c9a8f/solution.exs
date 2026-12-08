defmodule Solution do
  def part1(path) do
    {coords, n} = layout(path)
    mid = div(n - 1, 2)
    {id, _} = Enum.find(coords, fn {_, c} -> c == {mid, mid} end)
    id
  end

  def part2(path, pins_path) do
    {coords, _n} = layout(path)
    {pins, target} = parse_pins(pins_path)

    # All 8 rotations / reflections, followed by a translation fixed by the first pin.
    transforms =
      for sx <- [1, -1], sy <- [1, -1], swap <- [false, true] do
        fn {x, y} ->
          {a, b} = if swap, do: {y, x}, else: {x, y}
          {sx * a, sy * b}
        end
      end

    [{id0, {px, py}} | _] = pins

    answers =
      for t <- transforms,
          {ax, ay} = t.(Map.fetch!(coords, id0)),
          dx = px - ax,
          dy = py - ay,
          place = fn id ->
            {x, y} = t.(Map.fetch!(coords, id))
            {x + dx, y + dy}
          end,
          Enum.all?(pins, fn {id, pos} -> place.(id) == pos end),
          uniq: true do
        place.(target)
      end

    [{x, y}] = answers
    "#{x},#{y}"
  end

  # Returns a map of id => {x, y} in an arbitrary orientation, plus the side length.
  defp layout(path) do
    graph = parse(path)
    size = map_size(graph)
    n = round(:math.sqrt(size))
    true = n * n == size

    corners = for {id, ns} <- graph, length(ns) == 2, do: id
    c0 = Enum.min(corners)
    d0 = bfs(graph, c0)
    c1 = corners |> Enum.filter(&(Map.fetch!(d0, &1) == n - 1)) |> Enum.min()
    d1 = bfs(graph, c1)

    coords =
      Map.new(d0, fn {id, a} ->
        x = div(a - Map.fetch!(d1, id) + n - 1, 2)
        {id, {x, a - x}}
      end)

    {coords, n}
  end

  defp bfs(graph, start), do: bfs(graph, [start], 1, %{start => 0})

  defp bfs(_graph, [], _d, seen), do: seen

  defp bfs(graph, frontier, d, seen) do
    {next, seen} =
      Enum.reduce(frontier, {[], seen}, fn id, acc ->
        Enum.reduce(Map.fetch!(graph, id), acc, fn nb, {next, seen} ->
          if Map.has_key?(seen, nb),
            do: {next, seen},
            else: {[nb | next], Map.put(seen, nb, d)}
        end)
      end)

    bfs(graph, next, d + 1, seen)
  end

  defp parse(path) do
    path
    |> File.read!()
    |> String.split()
    |> Enum.reduce(%{}, fn line, graph ->
      [a, rest] = String.split(line, "-")
      a = String.to_integer(a)

      rest
      |> String.split(",")
      |> Enum.map(&String.to_integer/1)
      |> Enum.reduce(graph, fn b, g ->
        g
        |> Map.update(a, [b], &[b | &1])
        |> Map.update(b, [a], &[a | &1])
      end)
    end)
    |> Map.new(fn {k, v} -> {k, Enum.uniq(v)} end)
  end

  defp parse_pins(path) do
    {pins, [target]} =
      path
      |> File.read!()
      |> String.split()
      |> Enum.split_with(&String.contains?(&1, ","))

    pins =
      Enum.map(pins, fn line ->
        [_, id, x, y] = Regex.run(~r/^(\d+)-(-?\d+),(-?\d+)$/, line)
        {String.to_integer(id), {String.to_integer(x), String.to_integer(y)}}
      end)

    {pins, String.to_integer(target)}
  end
end
