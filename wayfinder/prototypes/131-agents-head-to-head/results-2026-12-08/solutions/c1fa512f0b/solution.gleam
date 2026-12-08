import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import simplifile

type Graph =
  Dict(Int, List(Int))

type Grid {
  Grid(
    /// Index of the last row/column (side length - 1).
    max: Int,
    positions: Dict(Int, #(Int, Int)),
  )
}

/// ID of the light in the middle of the grid.
pub fn part1(path: String) -> Int {
  let grid = solve_grid(path)
  let middle = #(grid.max / 2, grid.max / 2)
  let assert Ok(#(id, _)) =
    grid.positions
    |> dict.to_list
    |> list.find(fn(entry) { entry.1 == middle })
  id
}

/// Coordinates of the requested light once the grid is pinned in place.
pub fn part2(path: String, pins_path: String) -> String {
  let grid = solve_grid(path)
  let #(pins, target) = parse_pins(pins_path)
  let position = fn(id) {
    let assert Ok(p) = dict.get(grid.positions, id)
    p
  }

  // The eight rotations/reflections of the square.
  let symmetries = [
    fn(p: #(Int, Int)) { #(p.0, p.1) },
    fn(p: #(Int, Int)) { #(-p.0, p.1) },
    fn(p: #(Int, Int)) { #(p.0, -p.1) },
    fn(p: #(Int, Int)) { #(-p.0, -p.1) },
    fn(p: #(Int, Int)) { #(p.1, p.0) },
    fn(p: #(Int, Int)) { #(-p.1, p.0) },
    fn(p: #(Int, Int)) { #(p.1, -p.0) },
    fn(p: #(Int, Int)) { #(-p.1, -p.0) },
  ]

  let assert [#(first_id, first_at), ..] = pins
  let answers =
    symmetries
    |> list.filter_map(fn(turn) {
      let origin = turn(position(first_id))
      let place = fn(id) {
        let p = turn(position(id))
        #(p.0 - origin.0 + first_at.0, p.1 - origin.1 + first_at.1)
      }
      case list.all(pins, fn(pin) { place(pin.0) == pin.1 }) {
        True -> Ok(place(target))
        False -> Error(Nil)
      }
    })
    |> list.unique

  // Exactly one orientation must satisfy the pins.
  let assert [#(x, y)] = answers
  int.to_string(x) <> "," <> int.to_string(y)
}

fn read_lines(path: String) -> List(String) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

fn parse_int(text: String) -> Int {
  let assert Ok(n) = int.parse(string.trim(text))
  n
}

fn parse_pins(path: String) -> #(List(#(Int, #(Int, Int))), Int) {
  let assert [target, ..reversed] = list.reverse(read_lines(path))
  let pins =
    reversed
    |> list.reverse
    |> list.map(fn(line) {
      let assert Ok(#(id, at)) = string.split_once(line, "-")
      let assert Ok(#(x, y)) = string.split_once(at, ",")
      #(parse_int(id), #(parse_int(x), parse_int(y)))
    })
  #(pins, parse_int(target))
}

fn parse_graph(path: String) -> Graph {
  list.fold(read_lines(path), dict.new(), fn(graph, line) {
    let assert Ok(#(from, tos)) = string.split_once(line, "-")
    let from = parse_int(from)
    list.fold(string.split(tos, ","), graph, fn(graph, to) {
      let to = parse_int(to)
      graph
      |> connect(from, to)
      |> connect(to, from)
    })
  })
}

fn connect(graph: Graph, a: Int, b: Int) -> Graph {
  let neighbours = result.unwrap(dict.get(graph, a), [])
  case list.contains(neighbours, b) {
    True -> graph
    False -> dict.insert(graph, a, [b, ..neighbours])
  }
}

/// Breadth-first distances from `start` to every light.
fn distances(graph: Graph, start: Int) -> Dict(Int, Int) {
  bfs(graph, [start], 1, dict.from_list([#(start, 0)]))
}

fn bfs(
  graph: Graph,
  frontier: List(Int),
  depth: Int,
  seen: Dict(Int, Int),
) -> Dict(Int, Int) {
  case frontier {
    [] -> seen
    _ -> {
      let #(next, seen) =
        list.fold(frontier, #([], seen), fn(acc, node) {
          let assert Ok(neighbours) = dict.get(graph, node)
          list.fold(neighbours, acc, fn(acc, n) {
            let #(next, seen) = acc
            case dict.has_key(seen, n) {
              True -> acc
              False -> #([n, ..next], dict.insert(seen, n, depth))
            }
          })
        })
      bfs(graph, next, depth + 1, seen)
    }
  }
}

/// Assign grid coordinates using the distances from two adjacent corners.
fn solve_grid(path: String) -> Grid {
  let graph = parse_graph(path)
  let corners =
    graph
    |> dict.to_list
    |> list.filter(fn(entry) { list.length(entry.1) == 2 })
    |> list.map(fn(entry) { entry.0 })
  let assert [a, ..others] = corners
  let from_a = distances(graph, a)

  // The two nearest other corners are `max` steps away; the opposite is 2*max.
  let assert [#(max, b), ..] =
    others
    |> list.map(fn(c) {
      let assert Ok(d) = dict.get(from_a, c)
      #(d, c)
    })
    |> list.sort(fn(l, r) { int.compare(l.0, r.0) })
  let from_b = distances(graph, b)

  let positions =
    dict.map_values(from_a, fn(id, da) {
      let assert Ok(db) = dict.get(from_b, id)
      #({ da - db + max } / 2, { da + db - max } / 2)
    })
  Grid(max:, positions:)
}
