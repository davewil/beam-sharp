defmodule Solution do
  def parse(path) do
    path |> File.read!() |> String.split("\n", trim: true)
    |> Enum.reduce(%{}, fn line, g ->
      [a, rest] = String.split(String.trim(line), "-", parts: 2)
      a = String.to_integer(a)
      rest |> String.split(",", trim: true) |> Enum.map(&String.to_integer(String.trim(&1)))
      |> Enum.reduce(g, fn b, g ->
        g |> Map.update(a, MapSet.new([b]), &MapSet.put(&1, b))
          |> Map.update(b, MapSet.new([a]), &MapSet.put(&1, a))
      end)
    end)
  end

  def bfs(g, s), do: bfs(g, [s], %{s => 0})
  defp bfs(_g, [], d), do: d
  defp bfs(g, [h | t], d) do
    {q, d} =
      Enum.reduce(g[h], {[], d}, fn n, {q, d} ->
        if Map.has_key?(d, n), do: {q, d}, else: {[n | q], Map.put(d, n, d[h] + 1)}
      end)
    bfs(g, t ++ Enum.reverse(q), d)
  end

  # returns {n, %{id => {x, y}}}
  def layout(g) do
    n = g |> map_size() |> :math.sqrt() |> round()
    corners = for {k, v} <- g, MapSet.size(v) == 2, do: k
    c0 = hd(corners)
    d0 = bfs(g, c0)
    c1 = Enum.find(corners, &(d0[&1] == n - 1))
    d1 = bfs(g, c1)
    coords =
      Map.new(g, fn {k, _} ->
        y = div(d0[k] + d1[k] - (n - 1), 2)
        {k, {d0[k] - y, y}}
      end)
    {n, coords}
  end

  def part1(path) do
    {n, coords} = path |> parse() |> layout()
    m = div(n - 1, 2)
    Enum.find_value(coords, fn {k, v} -> if v == {m, m}, do: k end)
  end

  def part2(path, pins_path) do
    {n, coords} = path |> parse() |> layout()
    lines = pins_path |> File.read!() |> String.split("\n", trim: true) |> Enum.map(&String.trim/1)
    {pl, [target]} = Enum.split(lines, length(lines) - 1)
    pins =
      Enum.map(pl, fn l ->
        [id, xy] = String.split(l, "-")
        [x, y] = String.split(xy, ",") |> Enum.map(&String.to_integer/1)
        {String.to_integer(id), {x, y}}
      end)
    target = String.to_integer(target)
    m = n - 1
    tfs = [
      fn {x, y} -> {x, y} end, fn {x, y} -> {m - x, y} end,
      fn {x, y} -> {x, m - y} end, fn {x, y} -> {m - x, m - y} end,
      fn {x, y} -> {y, x} end, fn {x, y} -> {m - y, x} end,
      fn {x, y} -> {y, m - x} end, fn {x, y} -> {m - y, m - x} end
    ]
    [{id0, {px, py}} | _] = pins
    Enum.find_value(tfs, fn f ->
      {fx, fy} = f.(coords[id0])
      {dx, dy} = {px - fx, py - fy}
      move = fn id -> {a, b} = f.(coords[id]); {a + dx, b + dy} end
      if Enum.all?(pins, fn {id, p} -> move.(id) == p end) do
        {a, b} = move.(target)
        "#{a},#{b}"
      end
    end)
  end
end
