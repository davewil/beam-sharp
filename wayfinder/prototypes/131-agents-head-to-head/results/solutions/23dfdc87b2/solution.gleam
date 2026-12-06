import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile

type Graph =
  Dict(Int, List(Int))

fn num(s: String) -> Int {
  let assert Ok(n) = int.parse(string.trim(s))
  n
}

fn read_lines(path: String) -> List(String) {
  let assert Ok(c) = simplifile.read(path)
  c
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(l) { l != "" })
}

fn add(g: Graph, a: Int, b: Int) -> Graph {
  dict.upsert(g, a, fn(o) {
    case o {
      Some(l) -> [b, ..l]
      None -> [b]
    }
  })
}

fn parse_graph(path: String) -> Graph {
  read_lines(path)
  |> list.fold(dict.new(), fn(g, line) {
    let assert [a, rest] = string.split(line, "-")
    let a = num(a)
    string.split(rest, ",")
    |> list.map(num)
    |> list.fold(g, fn(g, b) { g |> add(a, b) |> add(b, a) })
  })
  |> dict.map_values(fn(_, v) { list.unique(v) })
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
        list.fold(frontier, #([], dist), fn(acc, n) {
          let #(nx, d) = acc
          let assert Ok(dn) = dict.get(d, n)
          let ns = dict.get(g, n) |> result.unwrap([])
          list.fold(ns, #(nx, d), fn(acc2, m) {
            let #(nx2, d2) = acc2
            case dict.has_key(d2, m) {
              True -> acc2
              False -> #([m, ..nx2], dict.insert(d2, m, dn + 1))
            }
          })
        })
      bfs_loop(g, next, dist)
    }
  }
}

@external(erlang, "erlang", "round")
fn float_round(f: Float) -> Int

fn isqrt(n: Int) -> Int {
  let assert Ok(f) = int.square_root(n)
  float_round(f)
}

fn embed(g: Graph) -> #(Dict(Int, #(Int, Int)), Int) {
  let n = isqrt(dict.size(g))
  let corners =
    dict.to_list(g)
    |> list.filter(fn(p) { list.length(p.1) == 2 })
    |> list.map(fn(p) { p.0 })
    |> list.sort(int.compare)
  let assert [c1, ..rest] = corners
  let d1 = bfs(g, c1)
  let assert Ok(c2) = list.find(rest, fn(c) { dict.get(d1, c) == Ok(n - 1) })
  let d2 = bfs(g, c2)
  let coords =
    dict.map_values(d1, fn(id, a) {
      let assert Ok(b) = dict.get(d2, id)
      let x = { a + { n - 1 } - b } / 2
      #(x, a - x)
    })
  #(coords, n)
}

pub fn part1(path: String) -> Int {
  let g = parse_graph(path)
  let #(coords, n) = embed(g)
  let m = { n - 1 } / 2
  let assert Ok(#(id, _)) =
    dict.to_list(coords) |> list.find(fn(p) { p.1 == #(m, m) })
  id
}

pub fn part2(path: String, pins_path: String) -> String {
  let g = parse_graph(path)
  let #(coords, _) = embed(g)
  let lines = read_lines(pins_path)
  let #(pin_lines, last) = list.split(lines, list.length(lines) - 1)
  let assert [q] = last
  let query = num(q)
  let pins =
    list.map(pin_lines, fn(l) {
      let assert [id, xy] = string.split(l, "-")
      let assert [x, y] = string.split(xy, ",")
      #(num(id), #(num(x), num(y)))
    })
  let orients =
    list.flat_map([False, True], fn(sw) {
      list.flat_map([1, -1], fn(fx) {
        list.map([1, -1], fn(fy) { #(sw, fx, fy) })
      })
    })
  let tf = fn(o: #(Bool, Int, Int), p: #(Int, Int)) {
    let #(u, v) = case o.0 {
      True -> #(p.1, p.0)
      False -> p
    }
    #(o.1 * u, o.2 * v)
  }
  let assert [#(id0, t0), ..] = pins
  let assert Ok(l0) = dict.get(coords, id0)
  let valid =
    list.filter_map(orients, fn(o) {
      let r0 = tf(o, l0)
      let t = #(t0.0 - r0.0, t0.1 - r0.1)
      let ok =
        list.all(pins, fn(p) {
          let assert Ok(l) = dict.get(coords, p.0)
          let r = tf(o, l)
          #(r.0 + t.0, r.1 + t.1) == p.1
        })
      case ok {
        True -> {
          let assert Ok(lq) = dict.get(coords, query)
          let r = tf(o, lq)
          Ok(int.to_string(r.0 + t.0) <> "," <> int.to_string(r.1 + t.1))
        }
        False -> Error(Nil)
      }
    })
  let assert [ans, ..] = valid
  ans
}
