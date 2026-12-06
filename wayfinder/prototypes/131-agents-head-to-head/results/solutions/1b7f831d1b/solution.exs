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
  defp bfs(g, frontier, d) do
    {next, d} =
      Enum.reduce(frontier, {[], d}, fn u, {nx, d} ->
        Enum.reduce(g[u], {nx, d}, fn v, {nx, d} ->
          if Map.has_key?(d, v), do: {nx, d}, else: {[v | nx], Map.put(d, v, d[u] + 1)}
        end)
      end)
    bfs(g, next, d)
  end

  # returns {n, %{id => {x,y}}}
  def coords(g) do
    n = g |> map_size() |> :math.sqrt() |> round()
    corners = for {k, s} <- g, MapSet.size(s) == 2, do: k
    a = hd(corners)
    da = bfs(g, a)
    [b, c] = Enum.filter(corners, &(da[&1] == n - 1))
    db = bfs(g, b)
    dc = bfs(g, c)
    m = for {v, d} <- da, into: %{} do
      {v, {div(d - db[v] + n - 1, 2), div(d - dc[v] + n - 1, 2)}}
    end
    {n, m}
  end

  def part1(path) do
    {n, m} = path |> parse() |> coords()
    h = div(n - 1, 2)
    Enum.find_value(m, fn {k, v} -> if v == {h, h}, do: k end)
  end

  def part2(path, pins_path) do
    {_n, m} = path |> parse() |> coords()
    lines = pins_path |> File.read!() |> String.split("\n", trim: true) |> Enum.map(&String.trim/1)
    {pl, [q]} = Enum.split(lines, -1)
    q = String.to_integer(q)
    pins = for l <- pl do
      [id, xy] = String.split(l, "-")
      [x, y] = String.split(xy, ",") |> Enum.map(&String.to_integer/1)
      {String.to_integer(id), {x, y}}
    end
    [{i1, {tx, ty}} | rest] = pins
    {x1, y1} = m[i1]
    mats = for a <- [1, -1], b <- [1, -1], swap <- [false, true], do: {a, b, swap}
    ap = fn {a, b, swap}, {x, y} -> if swap, do: {a * y, b * x}, else: {a * x, b * y} end
    {mat, {ox, oy}} =
      Enum.find_value(mats, fn mat ->
        {px, py} = ap.(mat, {x1, y1})
        off = {tx - px, ty - py}
        {ox, oy} = off
        ok = Enum.all?(rest, fn {id, t} ->
          {px, py} = ap.(mat, m[id])
          {px + ox, py + oy} == t
        end)
        if ok, do: {mat, off}
      end)
    {px, py} = ap.(mat, m[q])
    "#{px + ox},#{py + oy}"
  end
end
