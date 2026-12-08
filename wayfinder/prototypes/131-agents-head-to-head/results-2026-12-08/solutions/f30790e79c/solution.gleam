import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import simplifile

type Graph =
  Dict(Int, List(Int))

/// The ID of the light in the middle of the grid.
pub fn part1(path: String) -> Int {
  let #(positions, size) = layout(read_graph(path))
  let middle = { size - 1 } / 2
  let assert Ok(#(id, _)) =
    positions
    |> dict.to_list
    |> list.find(fn(entry) { entry.1 == #(middle, middle) })
  id
}

/// The coordinates of the target light after orienting the grid by the pins.
pub fn part2(path: String, pins_path: String) -> String {
  let #(positions, _) = layout(read_graph(path))
  let #(pins, target) = read_pins(pins_path)
  let assert [first, ..] = pins

  let orientations = [
    fn(p: #(Int, Int)) { #(p.0, p.1) },
    fn(p: #(Int, Int)) { #(0 - p.0, p.1) },
    fn(p: #(Int, Int)) { #(p.0, 0 - p.1) },
    fn(p: #(Int, Int)) { #(0 - p.0, 0 - p.1) },
    fn(p: #(Int, Int)) { #(p.1, p.0) },
    fn(p: #(Int, Int)) { #(0 - p.1, p.0) },
    fn(p: #(Int, Int)) { #(p.1, 0 - p.0) },
    fn(p: #(Int, Int)) { #(0 - p.1, 0 - p.0) },
  ]

  // Every orientation that fits all pins must agree on the answer.
  let answers =
    orientations
    |> list.filter_map(fn(orient) {
      let place = fn(id) {
        let assert Ok(p) = dict.get(positions, id)
        orient(p)
      }
      let anchor = place(first.0)
      let dx = { first.1 }.0 - anchor.0
      let dy = { first.1 }.1 - anchor.1
      let move = fn(id) {
        let p = place(id)
        #(p.0 + dx, p.1 + dy)
      }
      case list.all(pins, fn(pin) { move(pin.0) == pin.1 }) {
        True -> Ok(move(target))
        False -> Error(Nil)
      }
    })
    |> list.unique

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

fn read_graph(path: String) -> Graph {
  use graph, line <- list.fold(read_lines(path), dict.new())
  let assert Ok(#(from, rest)) = string.split_once(line, "-")
  let from = parse_int(from)
  use graph, to <- list.fold(string.split(rest, ","), graph)
  let to = parse_int(to)
  graph
  |> connect(from, to)
  |> connect(to, from)
}

fn connect(graph: Graph, a: Int, b: Int) -> Graph {
  use existing <- dict.upsert(graph, a)
  case existing {
    Some(neighbours) ->
      case list.contains(neighbours, b) {
        True -> neighbours
        False -> [b, ..neighbours]
      }
    None -> [b]
  }
}

fn read_pins(path: String) -> #(List(#(Int, #(Int, Int))), Int) {
  let assert [target, ..pins] = list.reverse(read_lines(path))
  let pins =
    pins
    |> list.reverse
    |> list.map(fn(line) {
      let assert Ok(#(id, coords)) = string.split_once(line, "-")
      let assert Ok(#(x, y)) = string.split_once(coords, ",")
      #(parse_int(id), #(parse_int(x), parse_int(y)))
    })
  #(pins, parse_int(target))
}

/// Grid position of every light, with one corner at the origin, and the side
/// length of the grid.
fn layout(graph: Graph) -> #(Dict(Int, #(Int, Int)), Int) {
  let corners =
    graph
    |> dict.filter(fn(_, neighbours) { list.length(neighbours) == 2 })
    |> dict.keys
  let assert [a, ..others] = corners
  let from_a = distances(graph, a)

  // The two corners adjacent to a are closer than the opposite one.
  let assert [b, ..] =
    list.sort(others, fn(p, q) {
      int.compare(distance(from_a, p), distance(from_a, q))
    })
  let side = distance(from_a, b)
  let from_b = distances(graph, b)

  let positions =
    dict.map_values(from_a, fn(id, da) {
      let db = distance(from_b, id)
      #({ da - db + side } / 2, { da + db - side } / 2)
    })
  #(positions, side + 1)
}

fn distance(found: Dict(Int, Int), id: Int) -> Int {
  dict.get(found, id) |> result.lazy_unwrap(fn() { panic as "unreachable" })
}

fn distances(graph: Graph, start: Int) -> Dict(Int, Int) {
  search(graph, [start], 1, dict.from_list([#(start, 0)]))
}

fn search(
  graph: Graph,
  frontier: List(Int),
  depth: Int,
  found: Dict(Int, Int),
) -> Dict(Int, Int) {
  case frontier {
    [] -> found
    _ -> {
      let #(next, found) =
        list.fold(frontier, #([], found), fn(state, id) {
          let assert Ok(neighbours) = dict.get(graph, id)
          list.fold(neighbours, state, fn(state, n) {
            let #(next, found) = state
            case dict.has_key(found, n) {
              True -> state
              False -> #([n, ..next], dict.insert(found, n, depth))
            }
          })
        })
      search(graph, next, depth + 1, found)
    }
  }
}
