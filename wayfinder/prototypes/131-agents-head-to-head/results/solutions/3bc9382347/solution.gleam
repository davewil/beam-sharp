import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import simplifile

type Graph =
  Dict(Int, List(Int))

fn lines(path: String) -> List(String) {
  let assert Ok(s) = simplifile.read(path)
  s
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
}

fn ints(s: String) -> List(Int) {
  s
  |> string.split(",")
  |> list.map(fn(x) { x |> string.trim |> int.parse |> result.unwrap(0) })
}

fn parse(path: String) -> Graph {
  list.fold(lines(path), dict.new(), fn(g, l) {
    case string.split_once(l, "-") {
      Ok(#(a, rest)) -> {
        let a = int.parse(a) |> result.unwrap(0)
        list.fold(ints(rest), g, fn(g, b) { add(add(g, a, b), b, a) })
      }
      Error(_) -> g
    }
  })
}

fn add(g: Graph, a: Int, b: Int) -> Graph {
  let cur = dict.get(g, a) |> result.unwrap([])
  case list.contains(cur, b) {
    True -> g
    False -> dict.insert(g, a, [b, ..cur])
  }
}

fn bfs(g: Graph, start: Int) -> Dict(Int, Int) {
  loop(g, [start], dict.from_list([#(start, 0)]), 0)
}

fn loop(
  g: Graph,
  frontier: List(Int),
  seen: Dict(Int, Int),
  d: Int,
) -> Dict(Int, Int) {
  case frontier {
    [] -> seen
    _ -> {
      let #(next, seen) =
        list.fold(frontier, #([], seen), fn(acc, n) {
          let neigh = dict.get(g, n) |> result.unwrap([])
          list.fold(neigh, acc, fn(acc, m) {
            let #(nx, sn) = acc
            case dict.has_key(sn, m) {
              True -> acc
              False -> #([m, ..nx], dict.insert(sn, m, d + 1))
            }
          })
        })
      loop(g, next, seen, d + 1)
    }
  }
}

fn isqrt(n: Int) -> Int {
  let assert Ok(f) = int.square_root(n)
  float_round(f)
}

@external(erlang, "erlang", "round")
fn float_round(f: Float) -> Int

/// local coordinates (up to symmetry) for every light
fn coords(g: Graph) -> #(Dict(Int, #(Int, Int)), Int) {
  let n = isqrt(dict.size(g))
  let corners =
    dict.to_list(g)
    |> list.filter(fn(p) { list.length(p.1) == 2 })
    |> list.map(fn(p) { p.0 })
    |> list.sort(int.compare)
  let assert [c0, ..rest] = corners
  let d0 = bfs(g, c0)
  let assert Ok(c1) = list.find(rest, fn(c) { dict.get(d0, c) == Ok(n - 1) })
  let d1 = bfs(g, c1)
  let m =
    dict.map_values(d0, fn(k, a) {
      let b = dict.get(d1, k) |> result.unwrap(0)
      let x = { a - b + n - 1 } / 2
      #(x, a - x)
    })
  #(m, n)
}

pub fn part1(path: String) -> Int {
  let #(m, n) = coords(parse(path))
  let mid = { n - 1 } / 2
  let assert Ok(#(id, _)) =
    dict.to_list(m) |> list.find(fn(p) { p.1 == #(mid, mid) })
  id
}

fn transforms() -> List(fn(#(Int, Int)) -> #(Int, Int)) {
  [
    fn(p: #(Int, Int)) { #(p.0, p.1) },
    fn(p: #(Int, Int)) { #(-p.0, p.1) },
    fn(p: #(Int, Int)) { #(p.0, -p.1) },
    fn(p: #(Int, Int)) { #(-p.0, -p.1) },
    fn(p: #(Int, Int)) { #(p.1, p.0) },
    fn(p: #(Int, Int)) { #(-p.1, p.0) },
    fn(p: #(Int, Int)) { #(p.1, -p.0) },
    fn(p: #(Int, Int)) { #(-p.1, -p.0) },
  ]
}

pub fn part2(path: String, pins_path: String) -> String {
  let #(m, _) = coords(parse(path))
  let ls = lines(pins_path)
  let assert Ok(query) = list.last(ls)
  let query = int.parse(query) |> result.unwrap(0)
  let pins =
    list.filter(ls, fn(l) { string.contains(l, "-") })
    |> list.map(fn(l) {
      let assert Ok(#(a, r)) = string.split_once(l, "-")
      let assert [x, y] = ints(r)
      #(int.parse(a) |> result.unwrap(0), #(x, y))
    })
  let assert Ok(#(qx, qy)) =
    transforms()
    |> list.find_map(fn(t) {
      let offs =
        list.map(pins, fn(p) {
          let assert Ok(l) = dict.get(m, p.0)
          let #(tx, ty) = t(l)
          #({ p.1 }.0 - tx, { p.1 }.1 - ty)
        })
      case list.unique(offs) {
        [#(ox, oy)] -> {
          let assert Ok(l) = dict.get(m, query)
          let #(tx, ty) = t(l)
          Ok(#(tx + ox, ty + oy))
        }
        _ -> Error(Nil)
      }
    })
  int.to_string(qx) <> "," <> int.to_string(qy)
}
