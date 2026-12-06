import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import simplifile

type Graph =
  Dict(Int, set.Set(Int))

fn add_one(g: Graph, a: Int, b: Int) -> Graph {
  dict.upsert(g, a, fn(o) {
    case o {
      Some(s) -> set.insert(s, b)
      None -> set.from_list([b])
    }
  })
}

fn add(g: Graph, a: Int, b: Int) -> Graph {
  g |> add_one(a, b) |> add_one(b, a)
}

fn parse_graph(path: String) -> Graph {
  let assert Ok(txt) = simplifile.read(path)
  txt
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
  |> list.fold(dict.new(), fn(g, line) {
    let assert Ok(#(a, rest)) = string.split_once(line, "-")
    let assert Ok(a) = int.parse(string.trim(a))
    string.split(rest, ",")
    |> list.fold(g, fn(g, b) {
      let assert Ok(b) = int.parse(string.trim(b))
      add(g, a, b)
    })
  })
}

fn bfs(g: Graph, start: Int) -> Dict(Int, Int) {
  bfs_loop(g, [start], dict.from_list([#(start, 0)]))
}

fn bfs_loop(
  g: Graph,
  frontier: List(Int),
  dist: Dict(Int, Int),
) -> Dict(Int, Int) {
  case frontier {
    [] -> dist
    _ -> {
      let #(next, dist) =
        list.fold(frontier, #([], dist), fn(acc, v) {
          let #(nx, d) = acc
          let dv = result.unwrap(dict.get(d, v), 0)
          let ns = result.unwrap(dict.get(g, v), set.new()) |> set.to_list
          list.fold(ns, #(nx, d), fn(acc, n) {
            let #(nx, d) = acc
            case dict.has_key(d, n) {
              True -> acc
              False -> #([n, ..nx], dict.insert(d, n, dv + 1))
            }
          })
        })
      bfs_loop(g, next, dist)
    }
  }
}

fn isqrt(n: Int) -> Int {
  let assert Ok(f) = int.square_root(n)
  float_round(f)
}

@external(erlang, "erlang", "round")
fn float_round(f: Float) -> Int

fn layout(g: Graph) -> #(Dict(Int, #(Int, Int)), Int) {
  let n = isqrt(dict.size(g))
  let corners =
    dict.to_list(g)
    |> list.filter(fn(p) { set.size(p.1) == 2 })
    |> list.map(fn(p) { p.0 })
    |> list.sort(int.compare)
  let assert [c, ..rest] = corners
  let d0 = bfs(g, c)
  let assert Ok(c2) = list.find(rest, fn(k) { dict.get(d0, k) == Ok(n - 1) })
  let d1 = bfs(g, c2)
  let m =
    dict.map_values(d0, fn(k, a) {
      let b = result.unwrap(dict.get(d1, k), 0)
      let y = { a + b - { n - 1 } } / 2
      #(a - y, y)
    })
  #(m, n)
}

pub fn part1(path: String) -> Int {
  let g = parse_graph(path)
  let #(m, n) = layout(g)
  let mid = { n - 1 } / 2
  let assert Ok(#(id, _)) =
    dict.to_list(m) |> list.find(fn(p) { p.1 == #(mid, mid) })
  id
}

fn nums(s: String) -> List(Int) {
  string.split(s, ",")
  |> list.map(fn(x) {
    let assert Ok(v) = int.parse(string.trim(x))
    v
  })
}

pub fn part2(path: String, pins_path: String) -> String {
  let g = parse_graph(path)
  let #(m, _) = layout(g)
  let assert Ok(txt) = simplifile.read(pins_path)
  let lines =
    txt
    |> string.split("\n")
    |> list.map(string.trim)
    |> list.filter(fn(l) { l != "" })
  let assert [l1, l2, l3, target, ..] = lines
  let pins =
    [l1, l2, l3]
    |> list.map(fn(l) {
      let assert Ok(#(a, r)) = string.split_once(l, "-")
      let assert Ok(a) = int.parse(a)
      let assert [x, y] = nums(r)
      #(a, x, y)
    })
  let assert Ok(t) = int.parse(target)
  let opts =
    list.flat_map([False, True], fn(sw) {
      list.flat_map([1, -1], fn(sx) {
        list.map([1, -1], fn(sy) { #(sw, sx, sy) })
      })
    })
  let tf = fn(o: #(Bool, Int, Int), p: #(Int, Int)) {
    let #(sw, sx, sy) = o
    let #(x, y) = p
    let #(u, v) = case sw {
      True -> #(y, x)
      False -> #(x, y)
    }
    #(sx * u, sy * v)
  }
  let get = fn(id) {
    let assert Ok(p) = dict.get(m, id)
    p
  }
  let assert [#(a1, px, py), ..] = pins
  let results =
    list.filter_map(opts, fn(o) {
      let #(bx, by) = tf(o, get(a1))
      let tx = px - bx
      let ty = py - by
      let apply = fn(id) {
        let #(x, y) = tf(o, get(id))
        #(x + tx, y + ty)
      }
      case list.all(pins, fn(p) { apply(p.0) == #(p.1, p.2) }) {
        True -> Ok(apply(t))
        False -> Error(Nil)
      }
    })
  let assert [#(x, y), ..] = results
  int.to_string(x) <> "," <> int.to_string(y)
}
