defmodule Solution do
  # The eight rotations/reflections of the square lattice.
  @symmetries for swap <- [false, true], sx <- [1, -1], sy <- [1, -1], do: {swap, sx, sy}

  def part1(path) do
    {coords, n} = path |> parse() |> embed()
    mid = div(n - 1, 2)
    {id, _} = Enum.find(coords, fn {_, pos} -> pos == {mid, mid} end)
    id
  end

  def part2(path, pins_path) do
    {coords, _n} = path |> parse() |> embed()
    {pins, target} = parse_pins(pins_path)
    [{first_id, {fx, fy}} | _] = pins

    answers =
      for sym <- @symmetries,
          {ox, oy} = transform(Map.fetch!(coords, first_id), sym),
          place = fn id ->
            {x, y} = transform(Map.fetch!(coords, id), sym)
            {x - ox + fx, y - oy + fy}
          end,
          Enum.all?(pins, fn {id, pos} -> place.(id) == pos end),
          uniq: true do
        place.(target)
      end

    [{x, y}] = answers
    "#{x},#{y}"
  end

  defp transform({x, y}, {swap, sx, sy}) do
    {a, b} = if swap, do: {y, x}, else: {x, y}
    {a * sx, b * sy}
  end

  defp parse(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.reduce(%{}, fn line, graph ->
      [from, tos] = line |> String.trim() |> String.split("-")
      from = String.to_integer(from)

      tos
      |> String.split(",", trim: true)
      |> Enum.reduce(graph, fn to, acc ->
        to = String.to_integer(String.trim(to))

        acc
        |> Map.update(from, [to], &[to | &1])
        |> Map.update(to, [from], &[from | &1])
      end)
    end)
    |> Map.new(fn {id, neighbours} -> {id, Enum.uniq(neighbours)} end)
  end

  # Lines "id-x,y" are pins; the line holding a bare id is the light to locate.
  defp parse_pins(path) do
    {pin_lines, [target]} =
      path
      |> File.read!()
      |> String.split()
      |> Enum.split_with(&String.contains?(&1, ","))

    pins =
      Enum.map(pin_lines, fn line ->
        [id, x, y] = String.split(line, ["-", ","], parts: 3)
        {String.to_integer(id), {String.to_integer(x), String.to_integer(y)}}
      end)

    {pins, String.to_integer(target)}
  end

  # Assigns every light a position in 0..n-1 using distances from two adjacent corners.
  defp embed(graph) do
    n = graph |> map_size() |> :math.sqrt() |> round()
    {corner_a, _} = Enum.find(graph, fn {_, ns} -> length(ns) == 2 end)
    from_a = distances(graph, corner_a)

    {corner_b, _} =
      Enum.find(graph, fn {id, ns} -> length(ns) == 2 and from_a[id] == n - 1 end)

    from_b = distances(graph, corner_b)

    coords =
      Map.new(from_a, fn {id, da} ->
        x = div(da - from_b[id] + n - 1, 2)
        {id, {x, da - x}}
      end)

    {coords, n}
  end

  defp distances(graph, start), do: bfs(graph, [start], 1, %{start => 0})

  defp bfs(_graph, [], _depth, seen), do: seen

  defp bfs(graph, frontier, depth, seen) do
    {next, seen} =
      Enum.reduce(frontier, {[], seen}, fn id, acc ->
        Enum.reduce(Map.fetch!(graph, id), acc, fn neighbour, {next, seen} ->
          if is_map_key(seen, neighbour) do
            {next, seen}
          else
            {[neighbour | next], Map.put(seen, neighbour, depth)}
          end
        end)
      end)

    bfs(graph, next, depth + 1, seen)
  end
end
