defmodule Solution do
  # ID of the light in the middle of the grid.
  def part1(path) do
    {coords, n} = path |> parse() |> layout()
    mid = div(n - 1, 2)
    {id, _} = Enum.find(coords, fn {_, p} -> p == {mid, mid} end)
    id
  end

  # Position of the target light once the pinned lights are in place.
  def part2(path, pins_path) do
    {coords, _n} = path |> parse() |> layout()
    {pins, target} = parse_pins(pins_path)
    [{first_id, first_pos} | _] = pins

    answers =
      for t <- transforms(),
          {ox, oy} = offset(first_pos, t.(Map.fetch!(coords, first_id))),
          place = fn id ->
            {x, y} = t.(Map.fetch!(coords, id))
            {x + ox, y + oy}
          end,
          Enum.all?(pins, fn {id, pos} -> place.(id) == pos end),
          uniq: true do
        place.(target)
      end

    # Exactly one orientation must fit the pins.
    [{x, y}] = answers
    "#{x},#{y}"
  end

  defp offset({px, py}, {x, y}), do: {px - x, py - y}

  # The eight rotations and reflections of the square grid.
  defp transforms do
    [
      fn {x, y} -> {x, y} end,
      fn {x, y} -> {-x, y} end,
      fn {x, y} -> {x, -y} end,
      fn {x, y} -> {-x, -y} end,
      fn {x, y} -> {y, x} end,
      fn {x, y} -> {-y, x} end,
      fn {x, y} -> {y, -x} end,
      fn {x, y} -> {-y, -x} end
    ]
  end

  defp lines(path) do
    path |> File.read!() |> String.split(["\r\n", "\n"], trim: true)
  end

  # Adjacency map: id => MapSet of neighbouring ids.
  defp parse(path) do
    Enum.reduce(lines(path), %{}, fn line, graph ->
      [from, rest] = line |> String.trim() |> String.split("-")
      from = String.to_integer(from)

      rest
      |> String.split(",")
      |> Enum.map(&String.to_integer/1)
      |> Enum.reduce(graph, fn to, g ->
        g |> link(from, to) |> link(to, from)
      end)
    end)
  end

  defp link(graph, a, b) do
    Map.update(graph, a, MapSet.new([b]), &MapSet.put(&1, b))
  end

  defp parse_pins(path) do
    {pins, [target]} = path |> lines() |> Enum.map(&String.trim/1) |> Enum.split(-1)

    pins =
      Enum.map(pins, fn line ->
        [id, pos] = String.split(line, "-", parts: 2)
        [x, y] = pos |> String.split(",") |> Enum.map(&String.to_integer/1)
        {String.to_integer(id), {x, y}}
      end)

    {pins, String.to_integer(target)}
  end

  # Grid coordinates (0..n-1) for every light, derived from the distances
  # to two adjacent corners A = (0,0) and B = (n-1,0):
  #   dA = x + y, dB = (n-1-x) + y
  defp layout(graph) do
    size = map_size(graph)
    n = round(:math.sqrt(size))
    true = n * n == size

    corners = for {id, adj} <- graph, MapSet.size(adj) == 2, do: id
    a = Enum.min(corners)
    from_a = distances(graph, a)
    b = corners |> Enum.filter(&(Map.fetch!(from_a, &1) == n - 1)) |> Enum.min()
    from_b = distances(graph, b)

    coords =
      Map.new(from_a, fn {id, da} ->
        x = div(da - Map.fetch!(from_b, id) + n - 1, 2)
        {id, {x, da - x}}
      end)

    {coords, n}
  end

  # Breadth-first search, one level at a time.
  defp distances(graph, start), do: bfs(graph, [start], 1, %{start => 0})

  defp bfs(_graph, [], _depth, seen), do: seen

  defp bfs(graph, frontier, depth, seen) do
    {next, seen} =
      Enum.reduce(frontier, {[], seen}, fn id, acc ->
        Enum.reduce(Map.fetch!(graph, id), acc, fn nb, {next, seen} ->
          if Map.has_key?(seen, nb),
            do: {next, seen},
            else: {[nb | next], Map.put(seen, nb, depth)}
        end)
      end)

    bfs(graph, next, depth + 1, seen)
  end
end
