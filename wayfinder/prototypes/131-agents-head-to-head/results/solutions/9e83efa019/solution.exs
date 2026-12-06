defmodule Solution do
  def parse(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.reduce(%{}, fn line, g ->
      [a, rest] = String.split(String.trim(line), "-", parts: 2)
      a = String.to_integer(a)
      rest |> String.split(",", trim: true) |> Enum.map(&String.to_integer(String.trim(&1)))
      |> Enum.reduce(g, fn b, g ->
        g
        |> Map.update(a, MapSet.new([b]), &MapSet.put(&1, b))
        |> Map.update(b, MapSet.new([a]), &MapSet.put(&1, a))
      end)
    end)
  end

  def bfs(g, s), do: bfs(g, :queue.from_list([s]), %{s => 0})
  defp bfs(g, q, dist) do
    case :queue.out(q) do
      {:empty, _} -> dist
      {{:value, u}, q} ->
        {q, dist} =
          Enum.reduce(g[u], {q, dist}, fn v, {q, d} ->
            if Map.has_key?(d, v), do: {q, d}, else: {:queue.in(v, q), Map.put(d, v, d[u] + 1)}
          end)
        bfs(g, q, dist)
    end
  end

  # local coordinates: %{id => {x, y}}
  def layout(g) do
    corners = for {k, v} <- g, MapSet.size(v) == 2, do: k
    a = Enum.min(corners)
    da = bfs(g, a)
    m = da |> Map.values() |> Enum.max() |> div(2)
    b = Enum.find(corners, fn c -> da[c] == m end)
    db = bfs(g, b)
    coords =
      Map.new(g, fn {k, _} ->
        {k, {div(da[k] - db[k] + m, 2), div(da[k] + db[k] - m, 2)}}
      end)
    {coords, m}
  end

  def part1(path) do
    g = parse(path)
    {coords, m} = layout(g)
    # center at (m/2, m/2)
    {id, _} = Enum.find(coords, fn {_, {x, y}} -> 2 * x == m and 2 * y == m end)
    id
  end

  def part2(path, pins_path) do
    g = parse(path)
    {coords, _} = layout(g)
    lines = pins_path |> File.read!() |> String.split("\n", trim: true) |> Enum.map(&String.trim/1)
    {pin_lines, [q]} = Enum.split(lines, -1)
    pins =
      Map.new(pin_lines, fn l ->
        [id, xy] = String.split(l, "-")
        [x, y] = String.split(xy, ",") |> Enum.map(&String.to_integer/1)
        {String.to_integer(id), {x, y}}
      end)
    q = String.to_integer(q)
    ids = Map.keys(pins)
    [first | _] = ids

    tfs = [
      fn {x, y} -> {x, y} end, fn {x, y} -> {-x, y} end,
      fn {x, y} -> {x, -y} end, fn {x, y} -> {-x, -y} end,
      fn {x, y} -> {y, x} end, fn {x, y} -> {-y, x} end,
      fn {x, y} -> {y, -x} end, fn {x, y} -> {-y, -x} end
    ]

    Enum.find_value(tfs, fn t ->
      {tx, ty} = t.(coords[first])
      {px, py} = pins[first]
      {dx, dy} = {px - tx, py - ty}
      f = fn id -> {x, y} = t.(coords[id]); {x + dx, y + dy} end
      if Enum.all?(ids, fn id -> f.(id) == pins[id] end) do
        {x, y} = f.(q)
        "#{x},#{y}"
      end
    end)
  end
end
