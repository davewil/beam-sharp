import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/set.{type Set}
import gleam/string
import simplifile

type Graph =
  Dict(Int, Set(Int))

type Point =
  #(Int, Int)

pub fn part1(path: String) -> Int {
  let #(positions, side) = layout(parse_graph(path))
  let middle = { side - 1 } / 2
  let assert Ok(#(id, _)) =
    positions
    |> dict.to_list
    |> list.find(fn(entry) { entry.1 == #(middle, middle) })
  id
}

pub fn part2(path: String, pins_path: String) -> String {
  let #(positions, _) = layout(parse_graph(path))
  let #(pins, target) = parse_pins(pins_path)
  let assert [#(first_id, first_at), ..] = pins
  let assert Ok(first) = dict.get(positions, first_id)
  let assert Ok(target_position) = dict.get(positions, target)

  // The eight rotations and reflections of the square grid.
  let orientations = [
    fn(p: Point) { #(p.0, p.1) },
    fn(p: Point) { #(-p.0, p.1) },
    fn(p: Point) { #(p.0, -p.1) },
    fn(p: Point) { #(-p.0, -p.1) },
    fn(p: Point) { #(p.1, p.0) },
    fn(p: Point) { #(-p.1, p.0) },
    fn(p: Point) { #(p.1, -p.0) },
    fn(p: Point) { #(-p.1, -p.0) },
  ]

  let candidates =
    list.filter_map(orientations, fn(orient) {
      let origin = orient(first)
      let place = fn(position) {
        let turned = orient(position)
        #(turned.0 - origin.0 + first_at.0, turned.1 - origin.1 + first_at.1)
      }
      let fits =
        list.all(pins, fn(pin) {
          let assert Ok(position) = dict.get(positions, pin.0)
          place(position) == pin.1
        })
      case fits {
        True -> Ok(place(target_position))
        False -> Error(Nil)
      }
    })

  // Exactly one answer must be consistent with the pins.
  let assert [#(x, y)] = list.unique(candidates)
  int.to_string(x) <> "," <> int.to_string(y)
}

fn read_lines(path: String) -> List(String) {
  let assert Ok(text) = simplifile.read(path)
  text
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

fn to_int(text: String) -> Int {
  let assert Ok(number) = int.parse(string.trim(text))
  number
}

fn parse_graph(path: String) -> Graph {
  use graph, line <- list.fold(read_lines(path), dict.new())
  let assert Ok(#(from, others)) = string.split_once(line, "-")
  let from = to_int(from)
  use graph, other <- list.fold(string.split(others, ","), graph)
  let other = to_int(other)
  graph
  |> connect(from, other)
  |> connect(other, from)
}

fn connect(graph: Graph, from: Int, to: Int) -> Graph {
  let neighbours = dict.get(graph, from) |> result.unwrap(set.new())
  dict.insert(graph, from, set.insert(neighbours, to))
}

fn parse_pins(path: String) -> #(List(#(Int, Point)), Int) {
  let #(pin_lines, target_lines) =
    list.partition(read_lines(path), string.contains(_, "-"))
  let pins =
    list.map(pin_lines, fn(line) {
      let assert Ok(#(id, at)) = string.split_once(line, "-")
      let assert Ok(#(x, y)) = string.split_once(at, ",")
      #(to_int(id), #(to_int(x), to_int(y)))
    })
  let assert [target] = target_lines
  #(pins, to_int(target))
}

/// Give every light a position in 0..side-1 on both axes, in an arbitrary
/// orientation, along with the side length of the grid.
fn layout(graph: Graph) -> #(Dict(Int, Point), Int) {
  let assert Ok(root) = float.square_root(int.to_float(dict.size(graph)))
  let side = float.round(root)
  let assert True = side * side == dict.size(graph)

  let corners =
    graph
    |> dict.filter(fn(_, neighbours) { set.size(neighbours) == 2 })
    |> dict.keys
  let assert [a, ..others] = corners
  let from_a = distances(graph, a)
  // A corner adjacent to `a` along one side of the square.
  let assert Ok(b) =
    list.find(others, fn(corner) { dict.get(from_a, corner) == Ok(side - 1) })
  let from_b = distances(graph, b)

  let positions =
    dict.map_values(from_a, fn(id, da) {
      let assert Ok(db) = dict.get(from_b, id)
      // da = x + y, db = (side - 1 - x) + y
      let x = { da - db + side - 1 } / 2
      #(x, da - x)
    })
  let assert True = dict.size(positions) == dict.size(graph)
  #(positions, side)
}

fn distances(graph: Graph, start: Int) -> Dict(Int, Int) {
  spread(graph, [start], 1, dict.from_list([#(start, 0)]))
}

/// Breadth-first search, one distance level at a time.
fn spread(
  graph: Graph,
  frontier: List(Int),
  distance: Int,
  seen: Dict(Int, Int),
) -> Dict(Int, Int) {
  case frontier {
    [] -> seen
    _ -> {
      let #(next, seen) =
        list.fold(frontier, #([], seen), fn(state, id) {
          let assert Ok(neighbours) = dict.get(graph, id)
          set.fold(neighbours, state, fn(state, neighbour) {
            let #(next, seen) = state
            case dict.has_key(seen, neighbour) {
              True -> state
              False -> #(
                [neighbour, ..next],
                dict.insert(seen, neighbour, distance),
              )
            }
          })
        })
      spread(graph, next, distance + 1, seen)
    }
  }
}
